CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE IF NOT EXISTS sedes (
  id SERIAL PRIMARY KEY,
  nombre TEXT NOT NULL UNIQUE,
  distrito TEXT NOT NULL,
  capacidad INTEGER NOT NULL CHECK (capacidad > 0)
);

CREATE TABLE IF NOT EXISTS reservas (
  id TEXT PRIMARY KEY,
  sede_id INTEGER NOT NULL REFERENCES sedes(id),
  espacio_numero INTEGER NOT NULL CHECK (espacio_numero BETWEEN 1 AND 60),
  email_cliente TEXT NOT NULL,
  inicio TIMESTAMPTZ NOT NULL,
  fin TIMESTAMPTZ NOT NULL,
  estado TEXT NOT NULL CHECK (estado IN ('pendiente_pago','confirmada','expirada','rechazada')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  paid_at TIMESTAMPTZ,
  CHECK (fin > inicio),
  EXCLUDE USING gist (
    sede_id WITH =,
    espacio_numero WITH =,
    tstzrange(inicio, fin) WITH &&
  ) WHERE (estado IN ('pendiente_pago','confirmada'))
);

CREATE INDEX IF NOT EXISTS idx_reservas_expirar ON reservas (created_at) WHERE estado = 'pendiente_pago';