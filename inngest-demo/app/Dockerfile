FROM node:20-alpine
WORKDIR /app
COPY package.json ./
RUN npm install --omit=dev
COPY server.js ./
EXPOSE 3000
# dd-trace must load before the other modules.
CMD ["node", "--require", "dd-trace/init", "server.js"]
