import 'package:material_ui/material_ui.dart';

import '../illustrations.dart';
import '../model.dart';
import '../state.dart';
import '../ui.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  String _profile = 'driver-ava';
  String _challenge = '';
  String _code = '';

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    return Scaffold(
      body: SafeArea(
        child: ScreenPage(
          refresh: false,
          children: [
            const Row(
              children: [
                BrandMark(),
                Spacer(),
                Pill('RUM DEMO', tone: Tone.gray),
              ],
            ),
            Container(
              padding: const EdgeInsets.all(27),
              decoration: BoxDecoration(
                color: C.ink,
                borderRadius: BorderRadius.circular(28),
              ),
              child: const Column(
                children: [
                  TruckArt(),
                  Gap(15),
                  Txt(
                    'Mobile RUM demo',
                    color: C.white,
                    size: 30,
                    weight: FontWeight.w700,
                    spacing: -1,
                    align: TextAlign.center,
                  ),
                  Gap(14),
                  Txt(
                    'Try sample jobs to explore RUM,\nsession replay, and traces.',
                    color: Color(0xffc6d9c1),
                    align: TextAlign.center,
                    height: 1.6,
                  ),
                ],
              ),
            ),
            AppCard(
              gap: 18,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Txt(
                      'Choose a demo role',
                      size: 21,
                      weight: FontWeight.w700,
                      spacing: -0.5,
                    ),
                    Gap(7),
                    Txt(
                      'Sign in with a demo profile. Each profile has its own '
                      'role and work queue.',
                      muted: true,
                      height: 1.5,
                    ),
                  ],
                ),
                Choices(
                  values: demoProfiles.keys.toList(),
                  value: _profile,
                  labels: demoProfiles,
                  onChanged: (p) => setState(() {
                    _profile = p;
                    _challenge = '';
                  }),
                ),
                if (_challenge.isNotEmpty) ...[
                  const Txt(
                    'Demo verification code: 123456. No text message is sent.',
                    muted: true,
                  ),
                  Field(
                    'Verification code',
                    value: _code,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    onChanged: (v) => setState(() => _code = v),
                  ),
                  AppButton(
                    'Verify and sign in',
                    onPress: () => app.loginOtp(_challenge, _code),
                  ),
                  AppButton(
                    'Back to profiles',
                    variant: ButtonVariant.ghost,
                    onPress: () => setState(() => _challenge = ''),
                  ),
                ] else ...[
                  AppButton(
                    'Continue with demo email',
                    icon: Icons.arrow_forward,
                    onPress: () => app.login(_profile),
                  ),
                  AppButton(
                    'Try demo phone sign-in',
                    icon: Icons.smartphone,
                    variant: ButtonVariant.secondary,
                    onPress: () async {
                      final id = await app.requestOtp(_profile);
                      setState(() {
                        _challenge = id;
                        _code = '';
                      });
                    },
                  ),
                ],
              ],
            ),
            const Txt(
              'Synthetic data. Demo use only.\nNot for live business operations.',
              muted: true,
              size: 12,
              align: TextAlign.center,
              height: 1.6,
            ),
          ],
        ),
      ),
    );
  }
}
