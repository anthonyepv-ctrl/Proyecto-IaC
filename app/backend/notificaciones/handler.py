import json
import os

import boto3
from botocore.exceptions import ClientError

ses = boto3.client("ses")

PLANTILLAS = {
    "ReservaPendiente": (
        "Reserva recibida: pendiente de pago",
        "Tu reserva {reserva_id} en la sede {sede_id}, espacio {espacio_numero}, "
        "del {inicio} al {fin}, está pendiente de pago. "
        "Si no se confirma el pago a tiempo, el espacio será liberado."
    ),
    "ReservaConfirmada": (
        "Reserva confirmada",
        "Tu pago fue recibido. Tu reserva {reserva_id} en la sede {sede_id}, "
        "espacio {espacio_numero}, del {inicio} al {fin}, está confirmada."
    ),
    "ReservaExpirada": (
        "Reserva expirada",
        "Tu reserva {reserva_id} en la sede {sede_id}, espacio {espacio_numero}, "
        "del {inicio} al {fin}, expiró por falta de pago y el espacio fue liberado."
    ),
}

CAMPOS = ("reserva_id", "sede_id", "espacio_numero", "inicio", "fin")


def enviar(destino, asunto, cuerpo):
    ses.send_email(
        Source=os.environ["SES_SENDER_EMAIL"],
        Destination={"ToAddresses": [destino]},
        Message={
            "Subject": {"Data": asunto, "Charset": "UTF-8"},
            "Body": {"Text": {"Data": cuerpo, "Charset": "UTF-8"}}
        }
    )


def procesar(record):
    evento = json.loads(record["body"])
    plantilla = PLANTILLAS.get(evento.get("detail-type"))

    if plantilla is None:
        return

    detalle = evento.get("detail") or {}
    asunto, cuerpo = plantilla
    cuerpo = cuerpo.format(**{campo: detalle.get(campo, "") for campo in CAMPOS})

    destinos = [
        destino for destino in (
            detalle.get("email_cliente"),
            os.environ.get("SES_RECIPIENT_EMAIL")
        ) if destino
    ]

    for destino in destinos:
        try:
            enviar(destino, asunto, cuerpo)
            return
        except ClientError:
            continue

    raise RuntimeError("No se pudo enviar el correo")


def lambda_handler(event, context):
    fallidos = []

    for record in event.get("Records", []):
        try:
            procesar(record)
        except Exception:
            fallidos.append({"itemIdentifier": record["messageId"]})

    return {"batchItemFailures": fallidos}