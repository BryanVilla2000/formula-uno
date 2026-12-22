# Se construye desde la raíz del repositorio (ver docker-compose.yml), porque el
# Cargo.lock del workspace vive allí.
FROM rust:1-slim AS build
WORKDIR /app
COPY Cargo.toml Cargo.lock ./
COPY backend ./backend
RUN cargo build --release -p funo-backend

FROM debian:stable-slim
RUN useradd --system --uid 10001 funo
COPY --from=build /app/target/release/funo-backend /usr/local/bin/funo-backend
USER funo
ENV PORT=8080
EXPOSE 8080
CMD ["funo-backend"]
