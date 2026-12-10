import json
import os

import boto3

from common.db import get_conn

events = boto3.client("events")


def lambda_handler(event, context):
    reserva_id = (event.get("detail") or {}).get("reserva_id")

    if not reserva_id:
        return {"statusCode": 400, "body": "reserva_id requerido"}

    cursor = get_conn().cursor()

    try:
        cursor.execute(
            """
            UPDATE reservas
            SET estado = 'confirmada', paid_at = NOW()
            WHERE id = %s AND estado = 'pendiente_pago'
            RETURNING id, sede_id, espacio_numero, email_cliente, inicio, fin
            """,
            (reserva_id,)
        )
        fila = cursor.fetchone()
    finally:
        cursor.close()

    if fila is None:
        return {"statusCode": 200, "body": "Sin cambios"}

    resultado = events.put_events(Entries=[{
        "Source": "tucochera.reservas",
        "DetailType": "ReservaConfirmada",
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
        raise RuntimeError("No se pudo publicar ReservaConfirmada")

    return {"statusCode": 200, "body": "Reserva confirmada"}