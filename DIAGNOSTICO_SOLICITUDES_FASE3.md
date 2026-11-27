# ARAUKA — Diagnóstico del flujo de solicitudes y contratación (Sprint 3.1)

Fecha de revisión: 21 de noviembre de 2026. Rama revisada: `feature/public-provider-discovery`, commit base `d7e8647`.

## Alcance y evidencia

Esta auditoría es exclusivamente local y estática. Se revisaron `src/App.tsx`, los componentes de perfiles públicos, los tipos TypeScript, `supabase/schema.sql`, las migraciones v0.5–v0.9.4.1 y el arnés autenticado `scripts/test-v09-supabase.mjs`. No se consultó Supabase ni se ejecutó SQL.

Según la evidencia ya registrada del proyecto, Staging tiene instaladas y probadas las bases v0.9–v0.9.4.1; el arnés también aporta evidencia previa de publicación, postulaciones de Profesional/Negocio/Empresa, selección y contacto bilateral. La presencia de otros archivos locales, especialmente v0.7 y v0.9.5, no demuestra que estén instalados. v0.9.5 sigue NO AUTORIZADA.

## Dictamen ejecutivo

ARAUKA dispone de un marketplace de solicitudes **abiertas**:

1. un Cliente o una Empresa con capacidad de contratación publica un trabajo;
2. prestadores con capacidad activa manifiestan interés;
3. el Cliente elige unilateralmente una de esas respuestas;
4. Cliente y prestador autorizan por separado compartir el contacto;
5. la RPC entrega el teléfono de la contraparte solo cuando ambos consentimientos existen;
6. el Cliente puede marcar el trabajo como terminado y evaluarlo.

Este flujo es reutilizable, pero todavía no equivale al flujo objetivo “Cliente solicita directamente a un prestador → prestador acepta o rechaza → ambas partes confirman el acuerdo”. El botón **Solicitar servicio** de la ficha pública solo copia la primera especialidad al formulario general y navega a `publicar`; no conserva el `user_id` del prestador ni crea una relación dirigida.

## Flujo frontend existente

| Etapa | Implementación actual | Estado |
|---|---|---|
| Directorio y ficha | `PublicProviderCard`, `PublicProviderProfile`, rutas `/#/{experiencia}/buscar` y `/#/{experiencia}/pro/{uuid}` | Implementado |
| Solicitar servicio | `PublicProviderProfile.onRequest` precarga una categoría y abre `publicar` | Parcial: pierde el prestador elegido |
| Crear solicitud | `postJob()` inserta en `jobs` un trabajo abierto sin `selected_pro_id` | Implementado para publicación abierta |
| Panel Cliente | `myJobs`, tarjetas, detalle, edición mientras siga abierto y sin selección | Implementado |
| Descubrimiento del prestador | `openOpportunities` filtra trabajos abiertos por categoría/localidad | Implementado con una limitación de autorización frontend |
| Responder | `interestInJob()` inserta una fila en `interests` con nota | Implementado |
| Seguimiento prestador | `myInterests` y “Mis postulaciones” | Implementado |
| Selección | `selectProfessional()` cambia `jobs` a `matched` y fija `selected_pro_id` | Implementado, pero es decisión unilateral del Cliente |
| Acuerdo bilateral | No existe un estado o confirmación de acuerdo por cada parte | Falta |
| Consentimiento de contacto | `clientConsent()`, `proConsent()` y `get_shared_contact()` | Implementado y separado de la selección |
| Finalización | `finishJob()` permite al Cliente pasar de `matched` a `completed` | Implementado unilateralmente |
| Evaluación | `reviewJob()` permite una evaluación Cliente → prestador por trabajo finalizado | Implementado |
| Cancelación | El estado `cancelled` existe, pero no se encontró una acción funcional de cancelación en la interfaz | Parcial |
| Adjuntos de solicitud | No existe control, tabla ni bucket para fotografías del trabajo solicitado | Falta |

La mayor parte de esta lógica está concentrada en `App.tsx`; no existe todavía un servicio o módulo específico de solicitudes/contratación.

## Esquema y controles reutilizables

### `jobs`

- Identifica al Cliente mediante `client_id`.
- Estados: `open`, `matched`, `completed`, `cancelled`.
- `selected_pro_id` representa al prestador elegido.
- `client_contact_consent` registra únicamente permiso para compartir contacto.
- Restricciones impiden seleccionar al propio Cliente, tener `matched/completed` sin prestador y consentir sin selección.
- `validate_job_update()` impide cambiar propietario, seleccionar a quien no respondió y realizar transiciones fuera del ciclo permitido. v0.6 añade que título, descripción, categoría y localidad solo se editan mientras el trabajo esté abierto y sin selección.

No contiene prestador destinatario, decisión del prestador, confirmaciones del acuerdo, clave de idempotencia ni adjuntos.

### `interests`

- Una fila representa la respuesta de un prestador a un trabajo abierto.
- `unique(job_id, pro_id)` impide una segunda respuesta del mismo prestador al mismo trabajo.
- `pro_contact_consent` es permiso de contacto, no aceptación contractual.
- El trigger impide cambiar `job_id` o `pro_id` después de crear la respuesta.

No representa rechazo, retirada, contraoferta, aceptación de una solicitud dirigida ni confirmación del acuerdo.

### Contactos privados

- `private_contacts` solo permite al propietario leer y escribir su teléfono.
- `get_shared_contact(uuid)` exige trabajo `matched/completed`, ambos consentimientos y que quien llama sea Cliente o prestador seleccionado.
- La RPC devuelve únicamente nombre y teléfono de la contraparte.

Este mecanismo es la pieza más sólida para reutilizar. No debe reemplazarse por lecturas directas ni ampliarse para revelar contacto antes del acuerdo.

### Notificaciones

v0.5 crea avisos internos al recibir interés, ser seleccionado y quedar habilitado el contacto. Los `event_key` únicos evitan duplicar esos avisos. v0.7 prepara entrega transaccional por correo, pero su archivo local no demuestra instalación; el flujo principal no debe depender de ella.

### Evaluaciones y portafolio

- `reviews` admite una evaluación por trabajo, solo del Cliente y después de `completed`.
- `portfolio` y su bucket público guardan trabajos del prestador; no son adjuntos de una solicitud.
- `company-documents` es privado y administrativo; nunca debe reutilizarse para solicitudes.

## RLS y privacidad observadas

- `jobs` tiene lectura pública para `anon` y `authenticated`. Por diseño actual, todas las publicaciones abiertas y también sus filas posteriores son legibles; por tanto, **no satisface** una futura solicitud dirigida que deba ser visible solo para Cliente y prestador.
- La inserción de `jobs`, tras v0.9, exige experiencia `cliente` o `empresa`.
- `interests` solo puede leerse por el prestador autor o por el Cliente dueño del trabajo.
- La inserción de `interests`, tras v0.9, exige experiencia `maestro` o `empresa` y un trabajo abierto ajeno.
- El Cliente dueño es quien puede actualizar `jobs`; los triggers limitan selección y transiciones.
- Solo el prestador autor puede actualizar su `interest`; el desbloqueo real sigue protegido por la RPC.
- No hay políticas de borrado para trabajos o respuestas desde el navegador.

Para el marketplace abierto, la lectura pública de `jobs` es coherente. Para solicitudes dirigidas o antecedentes sensibles, sería una exposición indebida si se reutiliza sin añadir visibilidad segura o una proyección pública separada.

## Compatibilidad de identidades

El backend v0.9 permite:

- publicar a experiencias `cliente` y `empresa`;
- responder a experiencias `maestro` —Profesional o Negocio— y `empresa`.

El arnés autenticado contiene casos positivos para Profesional independiente, Negocio independiente y Empresa pendiente, y un caso negativo para Cliente puro.

El frontend, en cambio, calcula `isPro` desde `profiles.is_professional`. Ese campo quedó como compatibilidad heredada y no es la fuente autorizada de capacidades v0.9. Una Empresa legítima puede tener experiencia `empresa` y aun así quedar detenida por `!isPro` en el panel de oportunidades o en `interestInJob()`. Esta es una incompatibilidad real entre frontend y RLS. La corrección debe usar `account_experiences` ya cargadas, no conceder permisos visualmente ni modificar `is_professional`.

La insignia empresarial no interviene en la autorización. La proyección v0.9.4.1 solo muestra **Empresa verificada** cuando `is_company_verified=true`; una Empresa pendiente puede ofrecer servicios sin recibir insignia falsa.

## Evaluación de las diez reglas objetivo

| Regla | Resultado actual |
|---|---|
| 1. Cliente solicita a un prestador real | **No**: publica al mercado; el prestador de la ficha no se conserva |
| 2. Prestador recibe y revisa la solicitud | **Parcial**: ve oportunidades abiertas y avisos solo después de responder/ser seleccionado; no recibe una solicitud dirigida |
| 3. Prestador responde, acepta o rechaza | **Parcial**: puede manifestar interés; no puede aceptar/rechazar una solicitud dirigida |
| 4. Ambas partes confirman el acuerdo | **No**: selección del Cliente y consentimientos de contacto no constituyen un acuerdo bilateral explícito |
| 5. Contacto oculto antes del acuerdo | **Protegido técnicamente por doble consentimiento**, aunque falta vincularlo a un acuerdo bilateral real |
| 6. Sin acceso a solicitudes ajenas | **Interests sí; jobs no**: los trabajos son públicos por diseño |
| 7. Estados persisten tras recarga | **Sí** para trabajos, intereses y consentimientos guardados en PostgreSQL |
| 8. Evitar duplicados | **Parcial**: `interests` tiene unicidad; `jobs` no tiene idempotencia y una doble petición puede crear dos solicitudes |
| 9. Tres identidades comerciales | **Backend sí; frontend incompleto para Empresa** por dependencia de `is_professional` |
| 10. Empresa pendiente sin insignia falsa | **Sí** mediante la RPC pública v0.9.4.1 |

## Riesgos concretos

1. **Solicitud al prestador equivocado o a nadie:** la ficha da una expectativa de contacto directo, pero crea una publicación general.
2. **Empresa bloqueada en interfaz:** RLS admite la operación, pero `isPro` puede impedirla antes de llegar al backend.
3. **Consentimiento confundido con acuerdo:** marcar permiso de teléfono no expresa aceptación de alcance, precio o ejecución.
4. **Solicitud dirigida expuesta si se añade solo en frontend:** `jobs` continúa con lectura pública; ocultarla visualmente no protege la fila.
5. **Duplicación de solicitudes:** no existe clave idempotente ni restricción equivalente para `jobs`.
6. **Actualizaciones concurrentes:** selección y consentimientos se ejecutan con updates directos. Los triggers protegen parte de la transición, pero no existe una RPC atómica para todo el acuerdo.
7. **Adjuntos inexistentes:** hoy solo pueden describirse trabajos en texto; reutilizar portafolio o documentos empresariales violaría propósito y privacidad.
8. **Finalización unilateral:** solo el Cliente marca `completed`; no existe confirmación del prestador ni disputa.

## Cambios frontend mínimos posteriores

Estos cambios no deben implementarse hasta contar con contrato de backend aprobado:

1. Conservar `provider.id` al pulsar **Solicitar servicio** y mostrar claramente el destinatario.
2. Separar “Publicar solicitud abierta” de “Solicitar a este prestador”.
3. Resolver capacidad de oferta desde `account_experiences`, eliminando `is_professional` como guard de autorización para Profesional, Negocio y Empresa.
4. Añadir bandejas diferenciadas: solicitudes recibidas, respuestas enviadas y acuerdos pendientes.
5. Mostrar acciones Aceptar/Rechazar y Confirmar acuerdo solo según estado devuelto por backend.
6. Deshabilitar envíos durante la petición y reutilizar una clave idempotente hasta obtener respuesta definitiva.
7. Mantener el contacto detrás de `get_shared_contact` o su evolución segura; nunca leer `private_contacts` de terceros.

## Backend necesario

El esquema actual no puede representar con seguridad todo el flujo objetivo. La ampliación mínima debe preservar `jobs`, `interests`, notificaciones y contactos, pero necesita como mínimo:

- destinatario opcional de la solicitud y visibilidad (`open` frente a dirigida);
- decisión explícita del prestador (`pending`, `accepted`, `rejected`), sin sobrecargar el consentimiento de contacto;
- confirmación separada de acuerdo por Cliente y prestador;
- transiciones atómicas mediante RPC, verificando `auth.uid()` y experiencias activas;
- idempotencia de creación y respuesta;
- RLS que limite solicitudes dirigidas a sus dos participantes y mantenga públicas solo las abiertas;
- eventos/notificaciones únicos para solicitud recibida, aceptación, rechazo y acuerdo confirmado;
- si se autorizan fotos, tabla y bucket privados específicos con propietario, vínculo a solicitud, MIME/tamaño y políticas de participantes.

No conviene almacenar estos datos en metadata Auth, `profiles`, portafolio o documentos empresariales.

## Propuesta por sprints pequeños

### Sprint 3.2 — Contrato y base segura

- Definir estados y transiciones exactas para solicitud abierta y dirigida.
- Preparar una migración incremental local con preflight, RLS y RPC idempotentes.
- Mantener compatibilidad con trabajos e intereses actuales.
- Añadir pruebas SQL/autenticadas de acceso propio/ajeno, capacidades y concurrencia.
- No modificar todavía la interfaz salvo tipos/adaptadores necesarios para probar el contrato.

### Sprint 3.3 — Solicitud dirigida y bandejas

- Conectar **Solicitar servicio** al destinatario real.
- Añadir creación dirigida, bandeja de solicitudes recibidas y aceptación/rechazo.
- Corregir guards de identidad usando experiencias persistidas.
- Mantener publicación abierta como flujo alternativo.

### Sprint 3.4 — Acuerdo y contacto

- Incorporar confirmación explícita de ambas partes.
- Habilitar consentimientos y contacto solo después del acuerdo confirmado.
- Añadir estados, notificaciones y recuperación ante recarga o reintento.

### Sprint 3.5 — Adjuntos y cierre, si producto lo aprueba

- Adjuntos privados de solicitud.
- Cancelación, finalización bilateral o reglas de disputa.
- Pruebas de moderación, conservación y evaluaciones futuras.

## Siguiente sprint recomendado

Comenzar por **Sprint 3.2 — Contrato y base segura**, sin interfaz nueva. Su alcance concreto debe ser: modelo dirigido compatible con `jobs`, RPC de creación idempotente, RPC de respuesta del prestador, confirmación bilateral, RLS participante/público y matriz autenticada para Cliente, Profesional, Negocio, Empresa y usuario ajeno. Este paso evita construir una UX que dependa de estados o permisos todavía inexistentes.

## Pruebas mínimas para Staging después de aprobar 3.2

1. Cliente crea una solicitud dirigida a cada identidad comercial real.
2. Pulsación/reintento con la misma clave produce una sola solicitud.
3. Solo destinatario y Cliente pueden leer la solicitud dirigida; anon y tercero reciben denegación o cero filas.
4. Destinatario puede aceptar o rechazar; otro prestador no puede responder.
5. Cliente y prestador confirman por separado; el acuerdo no queda confirmado con una sola parte.
6. `get_shared_contact` no entrega datos antes del acuerdo y de ambos consentimientos.
7. Profesional, Negocio y Empresa pueden responder según `account_experiences`; Cliente puro no.
8. Empresa pendiente opera sin insignia de verificación.
9. Recarga conserva estados y bandejas.
10. Solicitudes abiertas actuales, selección, notificaciones y evaluaciones siguen funcionando.
11. Si hay adjuntos, un tercero no puede listar, descargar ni adivinar sus objetos.
12. Reintentos y errores parciales no duplican solicitudes, respuestas, acuerdos ni notificaciones.

## Estado final

El proyecto está **READY para diseñar e implementar localmente Sprint 3.2**, pero **BLOCKED para implementar el flujo frontend completo** hasta disponer del contrato y controles de backend. No se requiere rediseñar el marketplace existente: `jobs`, `interests`, notificaciones y `get_shared_contact` constituyen una base reutilizable.
