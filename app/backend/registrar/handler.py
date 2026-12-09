import json
import os
from datetime import datetime

import boto3
import pg8000.dbapi

from common.db import get_conn

events = boto3.client("events")


def sqlstate(err):
    if err.args and isinstance(err.args[0], dict):
        return err.args[0].get("C")
    return None


def publicar_pendiente(datos):
    resultado = events.put_events(Entries=[{
        "Source": "tucochera.reservas",
        "DetailType": "ReservaPendiente",
        "Detail": json.dumps(datos, default=str),
        "EventBusName": os.environ["EVENT_BUS_NAME"]
    }])

    if resultado.get("FailedEntryCount", 0) > 0:
        raise RuntimeError("No se pudo publicar ReservaPendiente")


def procesar_registro(record):
    try:
        body = json.loads(record["body"])
    except (KeyError, json.JSONDecodeError, TypeError):
        return

    reserva_id = body.get("reserva_id")
    sede_id = body.get("sede_id")
    espacio_numero = body.get("espacio_numero")
    email_cliente = (body.get("email_cliente") or "").strip()
    inicio = body.get("inicio")
    fin = body.get("fin")

    if not all([reserva_id, sede_id, espacio_numero, email_cliente, inicio, fin]):
        return

    try:
        sede_id = int(sede_id)
        espacio_numero = int(espacio_numero)
        inicio_dt = datetime.fromisoformat(inicio.replace("Z", "+00:00"))
        fin_dt = datetime.fromisoformat(fin.replace("Z", "+00:00"))
    except (ValueError, TypeError):
        return

    if fin_dt <= inicio_dt or not (1 <= espacio_numero <= 60):
        return

    conn = get_conn()
    cursor = None
    insertada = False

    try:
        conn.autocommit = False
        cursor = conn.cursor()

        cursor.execute(
            "SELECT id FROM sedes WHERE id = %s FOR UPDATE",
            (sede_id,)
        )
        if cursor.fetchone() is None:
            conn.rollback()
            return

        try:
            cursor.execute(
                """
                INSERT INTO reservas (
                    id, sede_id, espacio_numero, email_cliente, inicio, fin, estado
                )
                VALUES (%s, %s, %s, %s, %s, %s, 'pendiente_pago')
                """,
                (reserva_id, sede_id, espacio_numero, email_cliente, inicio_dt, fin_dt)
            )
            conn.commit()
            insertada = True
        except pg8000.dbapi.DatabaseError as err:
            code = sqlstate(err)
            conn.rollback()

            if code == "23P01":
                cursor.execute(
                    """
                    INSERT INTO reservas (
                        id, sede_id, espacio_numero, email_cliente, inicio, fin, estado
                    )
                    VALUES (%s, %s, %s, %s, %s, %s, 'rechazada')
                    ON CONFLICT (id) DO NOTHING
                    """,
                    (reserva_id, sede_id, espacio_numero, email_cliente, inicio_dt, fin_dt)
                )
                conn.commit()
                return

            if code == "23505":
                return

            raise
    except Exception:
        try:
            conn.rollback()
        except Exception:
            pass
        raise
    finally:
        if cursor is not None:
            try:
                cursor.close()
            except Exception:
                pass
        try:
            conn.autocommit = True
        except Exception:
            pass

    if insertada:
        publicar_pendiente({
            "reserva_id": reserva_id,
            "sede_id": sede_id,
            "espacio_numero": espacio_numero,
            "email_cliente": email_cliente,
            "inicio": inicio,
            "fin": fin
        })


def lambda_handler(event, context):
    fallidos = []

    for record in event.get("Records", []):
        try:
            procesar_registro(record)
        except Exception:
            fallidos.append({"itemIdentifier": record["messageId"]})

    return {"batchItemFailures": fallidos}
