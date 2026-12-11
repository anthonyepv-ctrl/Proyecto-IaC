from datetime import datetime

from common.db import get_conn
from common.http import response


def listar_sedes():
    conn = get_conn()
    cursor = conn.cursor()
    cursor.execute(
        "SELECT id, nombre, distrito, capacidad FROM sedes ORDER BY id"
    )
    rows = cursor.fetchall()
    cursor.close()

    sedes = [
        {
            "id": row[0],
            "nombre": row[1],
            "distrito": row[2],
            "capacidad": row[3]
        }
        for row in rows
    ]
    return response(200, {"sedes": sedes})


def consultar_disponibilidad(params):
    sede_id = params.get("sede_id")
    inicio = params.get("inicio")
    fin = params.get("fin")

    if not sede_id or not inicio or not fin:
        return response(400, {"error": "Se requieren sede_id, inicio y fin"})

    try:
        sede_id = int(sede_id)
        inicio_dt = datetime.fromisoformat(inicio.replace("Z", "+00:00"))
        fin_dt = datetime.fromisoformat(fin.replace("Z", "+00:00"))
    except (ValueError, TypeError):
        return response(400, {
            "error": "Los parámetros tienen un formato inválido"
        })

    if fin_dt <= inicio_dt:
        return response(400, {"error": "fin debe ser posterior a inicio"})

    conn = get_conn()
    cursor = conn.cursor()

    cursor.execute("SELECT capacidad FROM sedes WHERE id = %s", (sede_id,))
    sede = cursor.fetchone()

    if sede is None:
        cursor.close()
        return response(404, {"error": "La sede no existe"})

    cursor.execute(
        """
        SELECT DISTINCT espacio_numero
        FROM reservas
        WHERE sede_id = %s
          AND estado IN ('pendiente_pago', 'confirmada')
          AND inicio < %s
          AND fin > %s
        ORDER BY espacio_numero
        """,
        (sede_id, fin_dt, inicio_dt)
    )
    ocupados = [row[0] for row in cursor.fetchall()]
    cursor.close()

    return response(200, {
        "disponibles": max(0, sede[0] - len(ocupados)),
        "ocupados": ocupados
    })


def consultar_reserva(reserva_id):
    conn = get_conn()
    cursor = conn.cursor()
    cursor.execute(
        """
        SELECT id, estado, sede_id, espacio_numero, inicio, fin
        FROM reservas
        WHERE id = %s
        """,
        (reserva_id,)
    )
    row = cursor.fetchone()
    cursor.close()

    if row is None:
        return response(200, {"reserva_id": reserva_id, "estado": "en_cola"})

    return response(200, {
        "reserva_id": row[0],
        "estado": row[1],
        "sede_id": row[2],
        "espacio_numero": row[3],
        "inicio": row[4],
        "fin": row[5]
    })


def lambda_handler(event, context):
    try:
        path = event.get("rawPath") or event.get("path", "")

        if path.endswith("/api/sedes"):
            return listar_sedes()

        if path.endswith("/api/disponibilidad"):
            return consultar_disponibilidad(
                event.get("queryStringParameters") or {}
            )

        if "/api/reservas/" in path:
            reserva_id = (
                (event.get("pathParameters") or {}).get("id")
                or path.rsplit("/", 1)[-1]
            )
            return consultar_reserva(reserva_id)

        return response(404, {"error": "Ruta no encontrada"})

    except Exception:
        return response(500, {"error": "Error interno del servidor"})