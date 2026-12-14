FROM node:22.22.0-bookworm-slim AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY tsconfig.json ./
COPY src ./src
RUN npm run build && npm prune --omit=dev

FROM node:22.22.0-bookworm-slim
WORKDIR /app
COPY --from=build /app/package*.json ./
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
COPY skills ./skills
ENV HOST=0.0.0.0 PORT=8080 DATA_DIR=/data RUNTIME_LOCATION=cloud-sandbox
RUN mkdir /data && chown node:node /data
USER node
EXPOSE 8080
CMD ["node", "dist/index.js"]
