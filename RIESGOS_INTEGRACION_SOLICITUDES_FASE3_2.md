# Riesgos y dependencias — integración frontend Sprint 3.3

Estado: análisis local posterior a la candidata v0.9.4.2.

## Bloqueos antes de integrar frontend

1. La migración debe superar revisión estática, preflight y postflight en Staging.
2. El arnés autenticado v0.9.4.2 debe probar RLS, actores, idempotencia, contacto y regresión del marketplace abierto.
3. Debe definirse UX para cancelación posterior a un acuerdo; v0.9.4.2 la bloquea deliberadamente.
4. Debe acordarse si las solicitudes se conservan/anónimizan al eliminar cuentas. La FK actual usa cascada para ser compatible con la base vigente y con limpieza de ensayo, pero no resuelve la futura política de retención v0.9.5.

## Riesgos específicos

- **Timeout tras crear:** si el frontend cambia la clave idempotente, duplicará la intención. Debe reutilizar el UUID.
- **Identidad incorrecta:** el frontend no puede usar `profiles.is_professional`; debe basarse en experiencias persistidas y en el UUID entregado por la proyección pública.
- **Fuga por consultas globales:** nunca agregar `direct_service_requests` a cargas anónimas o directorios. Solo se consulta con sesión y RLS.
- **Confundir acuerdo y contacto:** `agreement_confirmed` no revela teléfonos; ambos consentimientos siguen siendo obligatorios.
- **Estados optimistas falsos:** no mostrar aceptación, acuerdo o cancelación hasta leer la respuesta RPC.
- **Notificaciones ausentes:** 3.2 no crea avisos para solicitudes dirigidas. La UI debe refrescar explícitamente hasta que una migración posterior añada eventos idempotentes.
- **Empresa pendiente:** puede ser destinataria por capacidad, pero no puede mostrarse verificada salvo el booleano público real de v0.9.4.1.
- **Datos de solicitud:** descripción y localidad son privadas, pero el formulario debe seguir prohibiendo teléfono, correo o dirección exacta.
- **Historial:** rechazo y cancelación son terminales; no deben borrarse desde frontend.

## Dependencias frontend mínimas

- Tipos cerrados para los cinco estados.
- Servicio aislado para las seis RPC, sin `service_role`.
- Estado de formulario con UUID idempotente estable.
- Bandeja “Solicitudes recibidas” para Profesional, Negocio y Empresa.
- Bandeja “Solicitudes enviadas” para Cliente y Empresa contratante.
- Guard de capacidad basado en `my_account_experiences`.
- Estados de carga, reintento incierto y errores no enumerativos.
- Ningún cambio a rutas o componentes del marketplace abierto salvo enlace explícito entre ficha y formulario dirigido.

## Fuera de alcance

- Fotografías privadas y archivos adjuntos.
- Precio, pagos, contraofertas o mensajería.
- Cancelación/disputa posterior al acuerdo.
- Evaluación recíproca.
- Eliminación o anonimización de cuentas.

## Criterio READY para Sprint 3.3

Todos los controles del postflight deben ser verdaderos, la tabla debe iniciar vacía, el arnés autenticado debe limpiar sus cuentas sin residuos y el flujo abierto v0.9 debe seguir aprobando. Hasta entonces, la integración frontend permanece BLOCKED.
