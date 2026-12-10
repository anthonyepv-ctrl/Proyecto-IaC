import hmac
import json
import os

import boto3

from common.http import response

events = boto3.client("events")


def obtener_cabecera(event, nombre):
    for clave, valor in (event.get("headers") or {}).items():
        if clave.lower() == nombre:
            return valor
    return None


def lambda_handler(event, context):
    esperado = os.environ.get("WEBHOOK_SECRET", "")
    recibido = obtener_cabecera(event, "x-webhook-secret")

    if not esperado or not recibido:
        return response(401, {"error": "No autorizado"})

    if not hmac.compare_digest(recibido.encode(), esperado.encode()):
        return response(403, {"error": "No autorizado"})

    try:
        body = event.get("body") or "{}"
        if isinstance(body, str):
            body = json.loads(body)
    except json.JSONDecodeError:
        return response(400, {"error": "El body no contiene un JSON válido"})

    reserva_id = body.get("reserva_id")
    monto = body.get("monto")
    referencia_pago = body.get("referencia_pago")

    if not reserva_id or monto is None or not referencia_pago:
        return response(400, {
            "error": "Se requieren reserva_id, monto y referencia_pago"
        })

    try:
        resultado = events.put_events(Entries=[{
            "Source": "tucochera.pagos",
            "DetailType": "PagoConfirmado",
            "Detail": json.dumps({
                "reserva_id": reserva_id,
                "monto": monto,
                "referencia_pago": referencia_pago
            }),
            "EventBusName": os.environ["EVENT_BUS_NAME"]
        }])
    except Exception:
        return response(500, {"error": "Error interno del servidor"})

    if resultado.get("FailedEntryCount", 0) > 0:
        return response(502, {"error": "No se pudo publicar el pago"})

    return response(202, {"mensaje": "Pago recibido"})