# ARAUKA v0.9.4.2 — Contrato de solicitudes dirigidas

Estado: candidata local, NO AUTORIZADA para instalación. No reemplaza el marketplace de trabajos abiertos.

## Límites del contrato

Una solicitud dirigida es privada entre una cuenta con capacidad de contratación (`cliente` o `empresa`) y una cuenta prestadora activa (`maestro` Profesional/Negocio o `empresa`). No contiene teléfono, correo, dirección exacta, documentos ni insignias. Las fotografías quedan fuera de este sprint.

La tabla `direct_service_requests` es independiente de `jobs`. Esto mantiene sin cambios publicación abierta, `interests`, selección, `get_shared_contact()`, finalización y evaluaciones.

## Estados y transiciones

| Estado persistido | Significado | Transiciones autorizadas |
|---|---|---|
| `pending_response` | El Cliente creó la solicitud y el prestador aún no decide | Prestador → `provider_accepted` o `rejected`; Cliente → `cancelled` |
| `provider_accepted` | El prestador aceptó; falta confirmación explícita del Cliente | Cliente → `agreement_confirmed` o `cancelled`; prestador → `cancelled` |
| `rejected` | El prestador rechazó | Terminal |
| `agreement_confirmed` | Prestador aceptó y Cliente confirmó | Terminal en 3.2; habilita consentimientos de contacto |
| `cancelled` | Un participante canceló antes del acuerdo | Terminal |

La aceptación del prestador es su confirmación. La creación no se considera confirmación final del Cliente: después de la aceptación debe ejecutar `confirm_direct_service_agreement`. Los consentimientos de contacto no cambian el estado del acuerdo y pueden revocarse.

Las restricciones de tabla exigen coherencia entre estado y fechas. Toda escritura ordinaria está revocada para `authenticated`; las RPC bloquean filas con `FOR UPDATE` y validan actor y transición.

## RPC

### `create_direct_service_request`

Entradas: prestador, tipo, descripción, categoría, localidad y UUID de idempotencia. Requiere `auth.uid()`, capacidad de contratación y prestador activo según `account_experiences`. Una misma pareja `(client_id, idempotency_key)` devuelve el UUID ya creado solo si el payload coincide exactamente; reutilizar la clave con otros datos falla.

### `respond_to_direct_service_request`

Solo el `provider_id` y solo desde `pending_response`. Admite `accept` o `reject`.

### `confirm_direct_service_agreement`

Solo el `client_id` y solo desde `provider_accepted`.

### `cancel_direct_service_request`

- Cliente: desde `pending_response` o `provider_accepted`.
- Prestador: desde `provider_accepted`; mientras está pendiente debe rechazar en vez de cancelar.
- No permite cancelar después del acuerdo dentro de este sprint.

### `set_direct_request_contact_consent`

Solo participantes y únicamente en `agreement_confirmed`. Cada actor modifica exclusivamente su propia fecha de consentimiento. `false` revoca su consentimiento.

### `get_direct_request_shared_contact`

Solo devuelve nombre y teléfono de la contraparte cuando el acuerdo está confirmado, ambos consentimientos están activos y quien llama es participante. Reutiliza `private_contacts` sin otorgar SELECT sobre contactos ajenos.

## RLS y privilegios

- `anon`: sin SELECT de tabla y sin EXECUTE de RPC.
- `authenticated`: SELECT de filas propias mediante RLS; sin INSERT/UPDATE/DELETE directos; EXECUTE de las seis RPC.
- Tercero autenticado: RLS devuelve cero filas y las RPC rechazan la operación.
- `service_role`: no recibe EXECUTE ni privilegios directos mediante esta candidata.
- Propietario efectivo: rol confiable de instalación con `BYPASSRLS`; todas las RPC usan `SECURITY DEFINER`, `search_path=pg_catalog,public,pg_temp` y `row_security=off`.

## Idempotencia y concurrencia

La restricción única `(client_id,idempotency_key)` es la autoridad. `INSERT ... ON CONFLICT DO NOTHING` resuelve pulsaciones o reintentos concurrentes. Las transiciones bloquean la solicitud con `FOR UPDATE`; una segunda decisión encuentra un estado terminal y falla sin sobrescribir la primera.

El frontend 3.3 deberá generar un UUID una sola vez por intento lógico y conservarlo hasta recibir resultado definitivo. No debe generar otra clave al reintentar un timeout incierto.

## Compatibilidad y conservación

La migración no altera `jobs`, `interests`, `reviews`, `private_contacts`, notificaciones ni funciones existentes. Los participantes referencian `profiles` con `ON DELETE CASCADE`, igual que gran parte del modelo vigente: permite limpiar cuentas ficticias del arnés. Antes de habilitar eliminación real de cuentas, v0.9.5 deberá decidir si estas solicitudes se conservan o anonimizan; v0.9.5 permanece bloqueada.

## Pruebas

- Estáticas/locales: `scripts/v0942-directed-requests.test.mjs`, incluidas en `npm test`.
- Estructurales remotas de solo lectura: preflight y postflight SQL.
- Autenticadas reales: `scripts/test-v0942-supabase.mjs`, preparado pero NO ejecutado. Requiere autorización explícita, instalación previa en Staging y las mismas protecciones de destino de v0.9.
- Rollback: solo retira objetos si la tabla está vacía; cualquier solicitud bloquea el rollback.
