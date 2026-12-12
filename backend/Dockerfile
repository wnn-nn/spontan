FROM node:20-alpine

WORKDIR /app

COPY package*.json ./
RUN npm ci --omit=dev

COPY . .

RUN mkdir -p /app/uploads/event-posters /app/uploads/proposal-documents \
  && chown -R node:node /app

USER node

ENV PORT=8080
EXPOSE 8080

CMD ["npm", "start"]
