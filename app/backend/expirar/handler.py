import json
import os

import boto3

from common.db import get_conn

events = boto3.client("events")


def lambda_handler(event, context):
    conn = get_conn()
    cursor = conn.cursor()

    try:
        cursor.execute(
            """
            UPDATE reservas
            SET estado = 'expirada'
            WHERE estado = 'pendiente_pago'
              AND created_at < NOW() - INTERVAL '15 minutes'
            RETURNING id, sede_id, espacio_numero, email_cliente, inicio, fin
            """
        )
        filas = cursor.fetchall()
    finally:
        cursor.close()

    if not filas:
        return {"expiradas": 0}

    for fila in filas:
        resultado = events.put_events(Entries=[{
            "Source": "tucochera.reservas",
            "DetailType": "ReservaExpirada",
            "Detail": json.dumps({
                "reserva_id": fila[0],
                "sede_id": fila[1],
                "espacio_numero": fila[2],
                "email_cliente": fila[3],
                "inicio": fila[4],
                "fin": fila[5]
            }, default=str),
            "EventBusName": os.environ["EVENT_BUS_NAME"]
        }])

        if resultado.get("FailedEntryCount", 0) > 0:
            raise RuntimeError(f"No se pudo publicar ReservaExpirada para {fila[0]}")

    return {"expiradas": len(filas)}
