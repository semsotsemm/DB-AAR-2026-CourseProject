FROM node:24-bookworm-slim
WORKDIR /app
COPY package*.json ./
RUN npm ci --omit=dev --no-audit --no-fund
COPY server.mjs pages.mjs sessions.mjs ./
COPY db ./db
COPY src ./src
COPY public ./public
USER node
EXPOSE 4180
CMD ["node","server.mjs"]
