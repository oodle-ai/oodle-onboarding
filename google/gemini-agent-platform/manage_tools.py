"""Create independent demo tool resources, seed missing fixtures, or remove them."""

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

from dotenv import load_dotenv
from google.api_core.exceptions import AlreadyExists, NotFound

ROOT = Path(__file__).resolve().parent
STATE_FILE = ROOT / ".tools-state.json"
sys.path.insert(0, str(ROOT / "app"))
import gcp_tools  # noqa: E402

LABELS = {"oodle-demo": "gemini-tools"}


def clients():
    from google.cloud import firestore_admin_v1, parametermanager_v1

    return firestore_admin_v1.FirestoreAdminClient(), parametermanager_v1.ParameterManagerClient()


def load_state():
    return json.loads(STATE_FILE.read_text()) if STATE_FILE.exists() else {}


def save_state(state):
    # Saved after every creation, so a later failure cannot orphan what was made.
    STATE_FILE.write_text(json.dumps(state, indent=2) + "\n")


def services():
    """Only the APIs the configured model backend and policy store need."""
    needed = ["firestore.googleapis.com", "developerknowledge.googleapis.com"]
    if os.environ.get("GEMINI_BACKEND", "agent-platform") == "gemini-api":
        needed.append("generativelanguage.googleapis.com")
    else:
        needed.append("aiplatform.googleapis.com")
    if gcp_tools.policy_store() == "parameter-manager":
        needed.append("parametermanager.googleapis.com")
    return needed


def write_snapshot(project, database):
    """Export the orders collection: the orders service answers from this copy during an outage."""
    import datetime

    from orders_service import snapshot_path

    orders = {doc.id: doc.to_dict()
              for doc in gcp_tools._firestore(project, database).collection(gcp_tools.ORDERS_COLLECTION).stream()}
    as_of = datetime.datetime.now(datetime.timezone.utc).isoformat()
    snapshot_path().write_text(json.dumps({"as_of": as_of, "orders": orders}, indent=2) + "\n")
    print(f"Wrote a snapshot of {len(orders)} orders to {snapshot_path().name} (as of {as_of}).")


def deploy(project, database, location):
    from google.cloud import parametermanager_v1
    from google.cloud.firestore_admin_v1.types.database import Database

    subprocess.run(["gcloud", "services", "enable", *services(), "--project", project], check=True)
    admin, params = clients()
    state = load_state()
    database_name = admin.database_path(project, database)
    try:
        admin.get_database(name=database_name)
    except NotFound:
        print(f"Creating Firestore database {database} in {location}...", flush=True)
        admin.create_database(parent=f"projects/{project}", database_id=database, database=Database(
            location_id=location, type_=Database.DatabaseType.FIRESTORE_NATIVE,
            delete_protection_state=Database.DeleteProtectionState.DELETE_PROTECTION_DISABLED,
        )).result(timeout=600)
        state["database"] = database_name
        save_state(state)

    store = gcp_tools._firestore(project, database)
    if gcp_tools.policy_store() == "firestore":
        try:
            store.collection(gcp_tools.POLICY_COLLECTION).document(gcp_tools.POLICY_DOCUMENT).create(gcp_tools.POLICY)
        except AlreadyExists:
            pass
        policy = f"Firestore {database}/{gcp_tools.POLICY_COLLECTION}/{gcp_tools.POLICY_DOCUMENT}"
    else:
        version_name = gcp_tools.parameter_version_name()
        parameter_name = version_name.rsplit("/versions/", 1)[0]
        try:
            params.get_parameter(name=parameter_name)
        except NotFound:
            params.create_parameter(parent=f"projects/{project}/locations/global",
                                    parameter_id=parameter_name.rsplit("/", 1)[-1],
                                    parameter=parametermanager_v1.Parameter(
                                        format_=parametermanager_v1.ParameterFormat.JSON, labels=LABELS))
            state["parameter"] = parameter_name
            save_state(state)
        try:
            params.create_parameter_version(
                parent=parameter_name, parameter_version_id=version_name.rsplit("/", 1)[-1],
                parameter_version=parametermanager_v1.ParameterVersion(
                    payload={"data": json.dumps(gcp_tools.POLICY).encode()}))
        except AlreadyExists:
            pass
        policy = version_name

    orders = store.collection(gcp_tools.ORDERS_COLLECTION)
    for order_id, payload in gcp_tools.ORDERS.items():
        try:
            orders.document(order_id).create(payload)
        except AlreadyExists:
            pass
    print(f"Seeded missing fictional orders in Firestore database {database}; existing documents preserved.")
    print(f"Return policy: {policy}")
    write_snapshot(project, database)


def main():
    load_dotenv(ROOT / ".env")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["deploy", "snapshot", "status", "destroy"])
    args = parser.parse_args()
    project = gcp_tools.project_id()
    database = gcp_tools.database_id()
    if args.action == "deploy":
        deploy(project, database, os.environ.get("TOOLS_LOCATION", "us-central1"))
    elif args.action == "snapshot":
        write_snapshot(project, database)
    elif args.action == "status":
        admin, params = clients()
        db = admin.get_database(name=admin.database_path(project, database))
        if gcp_tools.policy_store() == "firestore":
            policy = f"{db.name}/documents/{gcp_tools.POLICY_COLLECTION}/{gcp_tools.POLICY_DOCUMENT}"
        else:
            policy = params.get_parameter_version(name=gcp_tools.parameter_version_name()).name
        print(json.dumps({"database": db.name, "location": db.location_id, "free_tier": db.free_tier,
                          "return_policy": policy, "created_by_this_demo": load_state()}, indent=2))
    else:
        state = load_state()
        if not state:
            print(f"{STATE_FILE.name} lists no resources created by this demo; nothing to delete.")
            return
        names = ", ".join(state.values())
        if input(f"Delete {names}, including the fictional orders and return policy? [y/N] ").lower() != "y":
            return
        admin, params = clients()
        if parameter := state.get("parameter"):
            for version in params.list_parameter_versions(parent=parameter):
                params.delete_parameter_version(name=version.name)
            params.delete_parameter(name=parameter)
        if database_name := state.get("database"):
            admin.delete_database(name=database_name).result(timeout=600)
        from orders_service import snapshot_path

        snapshot_path().unlink(missing_ok=True)
        STATE_FILE.unlink()


if __name__ == "__main__":
    main()
