# ---- Stage 1: install production dependencies ----
FROM node:22-alpine3.22 AS build
WORKDIR /app
COPY app/package.json app/package-lock.json ./
RUN npm ci --omit=dev

# ---- Stage 2: minimal runtime image ----
FROM node:22-alpine3.22
ENV NODE_ENV=production
WORKDIR /app
COPY --from=build /app/node_modules ./node_modules
COPY app/package.json ./
COPY app/src ./src
USER node
EXPOSE 3000
CMD ["node", "src/server.js"]
