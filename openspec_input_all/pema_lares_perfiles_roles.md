---
noteId: "2c17aec0428111f19e45b1ec7d5cc7f3"
tags: []

---

# LARES – Perfiles de Usuario, Roles y Épicas Funcionales
## Versión 1.0 – Enriquecido con MIR-LARES-DSI-ARQUITECTURA v1.10, MIR-LARES-MANUAL_USUARIO v1.7 y Metodología Ágil v1.0.0

---

## 1. Estructura de Grupos de Usuario

LARES define dos grandes grupos de usuarios:

| Grupo | Descripción |
|-------|-------------|
| **Ejecutores y supervisores** | Perfiles con permisos amplios. Son CNP y SGPI. Graban/modifican datos y suben documentos. Ejecutan el flujo principal de los procedimientos. |
| **Participantes en procedimientos** | Perfiles más restrictivos. Otros ministerios, ACNUR. Tareas puntuales o consulta. |

---

## 2. Catálogo Completo de Perfiles

### 2.1 Perfiles de la OAR / SGPI (CNP + SGPI)

| ID Perfil GEIDI | Nombre Funcional | Acceso por defecto | Procedimientos |
|-----------------|------------------|--------------------|----------------|
| `LARES_DGP_PI` | Oficial DGP – Protección Internacional (Territorio) | Listado de solicitantes con voluntad de solicitar asilo (pendientes de Formulación) | PI Territorio |
| `LARES_DGP_PE` | Oficial DGP – Protección Internacional (Frontera/CIE) | Listado de solicitantes en Frontera/CIE | PI Frontera/CIE |
| `LARES_SUPERVISOR` | Supervisor OAR (Territorio) | "Mis Expedientes" (fases post-Presentación) | PI Territorio, Apátrida, Dublín, Recursos |
| `LARES_SUPERVISOR_PE` | Supervisor OAR (Frontera/CIE) | "Mis Expedientes" (fases post-Presentación) en Frontera | PI Frontera/CIE |
| `LARES_INSTRUCTOR` | Instructor de Protección Internacional | "Mis Expedientes" asignados | PI, Apátrida, Ceses, Recursos |
| `LARES_GESTION_ADMINISTRATIVA_PE` | Gestión Administrativa (Frontera/CIE) | Funcionalidades Frontera/CIE – **Sin** plantillas ni tramitación | PI Frontera/CIE (soporte) |
| `LARES_INST_PENITENCIARIAS` | Instituciones Penitenciarias (CIE) | Listado de solicitantes en CIE | PI Frontera/CIE (consulta) |

### 2.2 Perfiles CIAR (Comisión Interministerial de Asilo y Refugio)

| ID Perfil GEIDI | Nombre Funcional | Acceso | Permisos clave |
|-----------------|------------------|--------|----------------|
| `LARES_MIEMBRO_CIAR_REVISOR` | Miembro CIAR – Revisor | Vista de detalle de la CIAR | Revisión de expedientes, añadir comentarios/alegaciones, consultar documentos |
| `LARES_MIEMBRO_CIAR_DECISOR` | Miembro CIAR – Decisor | Vista de detalle de la CIAR | Ídem Revisor + cierre y celebración de CIAR, firma del acta |

### 2.3 Perfiles de Otros Organismos

| ID Perfil GEIDI | Organismo | Funcionalidad principal |
|-----------------|-----------|------------------------|
| `LARES_MAE` | MAEC (Ministerio Asuntos Exteriores) | Comunicación resoluciones a individuos fuera de España, solicitud de informes a embajadas |
| `LARES_ACNUR` | ACNUR | Consulta de expedientes, carga de informes ACNUR en expedientes |

---

## 3. Menú Principal por Perfil

| Opción de Menú                          | DGP_PI | DGP_PE | SUPERVISOR | INSTRUCTOR | CIAR | MAE |
|----------------                         |--------|--------|------------|------------|------|-----|
| Inicio (Manifestación voluntad / citas) | ✅     | ✅    | ❌         | ❌        | ❌   | ❌ |
| Mis Expedientes                         | ❌     | ❌    | ✅         | ✅        | ❌   | ❌ |
| Protección Internacional                | ✅     | ✅    | ✅         | ✅        | ❌   | ❌ |
| Apátrida                                | ✅     s| ❌    | ✅         | ✅        | ❌   | ❌ |
| Dublín Incoming                         | ✅     | ❌    | ✅         | ✅        | ❌   | ❌ |
| Dublín Outgoing                         | ✅     | ❌    | ✅         | ✅        | ❌   | ❌ |
| Recursos                                | ✅     | ❌    | ✅         | ✅        | ❌   | ❌ |
| Calendario (Citas)                      | ✅     | ✅    | ✅         | ✅        | ❌   | ❌ |
| Instructores (asignación)               | ❌     | ❌    | ✅         | ❌        | ❌   | ❌ |
| Plantillas                              | ❌     | ❌    | ✅         | ✅        | ❌   | ❌ |
| Alertas                                 | ❌     | ❌    | ✅         | ✅        | ❌   | ❌ |

---

## 4. Autenticación y Autorización

- **Portal**: GEIDI (GEIDI-FRONT + GEIDI-BACK)
- **Métodos**: AutenticA (certificado electrónico / DNIe), Cl@ve (pasarela SGAD), LDAP (solo SGPI en fallback)
- **Tokens**: JWT emitidos por GEIDI, validados en cada microservicio
- **Multi-perfil**: Un mismo usuario puede tener varios perfiles. Selección en GEIDI al login. Cambio de perfil requiere re-login (logout + login nuevo perfil).
- **API Manager**: 3Scale de RedHat como API Gateway para seguridad de APIs entre microservicios y externos.

---

## 5. Épicas e Historias de Usuario Clave (Metodología Ágil v1.0.0)

### Épica 1: Gestión de Solicitudes de Protección Internacional

| ID Jira | Historia de Usuario | Perfil actor | Criterio clave |
|---------|--------------------|--------------|-|
| LARESDESA-14 | Como Instructor, quiero actualizar el asunto de resoluciones enviadas al Portafirmas AGE con el formato `Criterio de [Nombre y apellidos] – [Lugar formalización]` | LARES_INSTRUCTOR | Tiempo máx. actualización: 30s/doc |
| LARESDESA-17 | Como usuario OAR en Frontera/CIE, quiero que la pantalla de motivos de urgencia sea siempre editable, agrupe "Otros motivos" y marque automáticamente urgentes las solicitudes CIE | DGP_PE, SUPERVISOR_PE, GESTION_ADMINISTRATIVA_PE, INSTRUCTOR | Solicitudes origen CIE: urgentes por defecto |
| LARESDESA-20 | Como usuario OAR, quiero registrar la fecha/hora de firma manual y recibir aviso automático si el reexamen se presenta fuera del plazo de 2 días hábiles | DGP_PE, SUPERVISOR_PE, GESTION_ADMINISTRATIVA_PE, INSTRUCTOR | Plazo reexamen: ≤ 2 días hábiles desde firma manual |
| LARESDESA-22 | Como Administrador, quiero crear el perfil `LARES_GESTION_ADMINISTRATIVA_PE` con acceso a Frontera/CIE pero sin gestión de plantillas ni tramitación de expedientes | Administrador | Mismo alcance que SUPERVISOR_PE excepto plantillas y tramitación |
| LARESDESA-23 | Como usuario OAR (SUPERVISOR_PE, GESTION_ADMINISTRATIVA_PE, INSTRUCTOR), quiero poder dar de alta nuevas solicitudes PI en Frontera/CIE igual que los perfiles DGP | SUPERVISOR_PE, GESTION_ADMINISTRATIVA_PE, INSTRUCTOR | Altas PI Frontera habilitadas para todos los perfiles OAR |

### Épica 2: Gestión Documental y Firma

| Funcionalidad | Descripción | Microservicio |
|---------------|-------------|---------------|
| Firma biométrica en presentación | Firma del Documento de Derechos del Individuo y relato de hechos con Viafirma Documents | LARES-ORQUESTADOR-PI + PMICROFIRMABIO |
| Firma biométrica en entrevista | Firma del documento de segunda entrevista | LARES-ORQUESTADOR-PI |
| Portafirmas AGE | Envío de resoluciones al Portafirmas de la AGE para firma jerárquica | LARES-ORQUESTADOR-PI, SADPFIRMA |
| Gestión OpenText | Almacenamiento ENI/NTI de toda la documentación del expediente | PMICRODMS → OpenText |
| Firma manual (adjunto) | Registro de fecha/hora de firma cuando no se usa biométrica | LARES-ORQUESTADOR-PI |

### Épica 3: Control de Plazos y Alertas (PEMA)

| ID Alerta | Tipo | Plazo | Perfil destinatario |
|-----------|------|-------|---------------------|
| ALT-001 | Plazo admisión Frontera | 4 semanas desde presentación | INSTRUCTOR, SUPERVISOR_PE |
| ALT-002 | Deadline procedimiento frontera admin | 6 semanas (APR Art.43) | INSTRUCTOR, SUPERVISOR |
| ALT-003 | Deadline total Frontera 12 semanas | 12 semanas (APR plazo ordinario) | SUPERVISOR, DGP_PE |
| ALT-004 | Deadline total Frontera 16 semanas | 16 semanas (APR plazo excepcional) | SUPERVISOR, DGP_PE |
| ALT-005 | Reexamen fuera de plazo | > 2 días hábiles desde firma manual | DGP_PE, INSTRUCTOR |
| ALT-006 | Solicitud urgente CIE | Al crear solicitud en CIE | DGP_PE, SUPERVISOR_PE |

---

## 6. Modelo de Datos por Microservicio (resumen)

| Microservicio | Entidades principales |
|---------------|-----------------------|
| LARES-SOLICITANTES | Ficha del individuo, NIE/referencia, datos filiación, vulnerabilidades, relaciones familiares |
| LARES-EXPEDIENTES | Expediente (PI/Apátrida/Cese/Dublín/Recurso), estado, historial de tramitación, documentación |
| LARES-ORQUESTADOR-PI | Workflow Camunda PI Territorio+Frontera, eventos de tramitación, firma biométrica |
| LARES-ORQUESTADOR-DUBLIN | Workflow Camunda Dublín Incoming + Outgoing, traslados, plazos |
| LARES-ORQUESTADOR-REASENTAMIENTOS | Workflow Camunda Reasentamiento, traslado final |
| LARES-ORQUESTADOR-APATRIDA | Workflow Camunda Estatuto Apátrida |
| LARES-ORQUESTADOR-CESES | Workflow Camunda Cese/Revocación PI, PS, Apátrida |
| LARES-ORQUESTADOR-RECURSOS | Workflow Camunda Recursos Administrativos y Judiciales |
| LARES-ALERTAS | Alertas de plazos frontera, urgencias CIE |
| LARES-CITAS | Gestión de citas: formulación, presentación, segunda entrevista |
| LARES-CIAR | Gestión de CIAR: sesiones, miembros, expedientes, actas |
| LARES-NOTIFICACIONES | Notifica (SADNOT), TEU/BOE (SADTEU), notificaciones electrónicas |
| LARES-PLANTILLAS | Plantillas de documentos (resoluciones, propuestas, actas) |
| LARES-INSTRUCTORES | Asignación de instructores, carga de trabajo, reasignación masiva |
| LARES-ADEXTTRA | Integración bidireccional con DGP/ADEXTTRA (filiaciones, documentos CNP) |
| LARES-BUSQUEDAS | Búsqueda avanzada de solicitantes y expedientes (cross-microservicio) |
| LARES-CATALOGOS | Catálogos de valores: países, idiomas, motivos, tipos, etc. |
| LARES-VIS | Integración con VIS (MAEC) para visados |
| LARES-SEDE | Portal Sede Electrónica (SADCC Carpeta Ciudadana) |
| LARES-ENI | Expediente electrónico ENI/NTI (PMICRODMS → OpenText) |
| LARES-GEISER | Registro electrónico (SADREG → GEISER) |

---

## 7. Flujo de Tramitación PI – Visión Operativa por Perfil

```
FORMULACIÓN
  Actor: LARES_DGP_PI / LARES_DGP_PE
  Inicio: Via ADEXTTRA (DGP envía) o creación manual en LARES
  Acciones: Alta solicitante, cita, foto, datos básicos

PRESENTACIÓN
  Actor: LARES_DGP_PI / LARES_DGP_PE
  Acciones: Registro asistentes, firma biométrica DDI (Documento Derechos Individuo),
             cumplimentación Ficha Solicitante, cuestionarios, entrevista (relato + audio),
             firma biométrica solicitud y relato, resguardo

ADMISIÓN A TRÁMITE
  Actor: LARES_INSTRUCTOR (propuesta) + LARES_SUPERVISOR (validación)
  Territorio: criterio admisión, plantilla, firma, notificación
  Frontera/CIE: Plazo 4 semanas. Inadmisión → notificación presencial → opción reexamen (2 días hábiles)
  Reexamen: Actor LARES_DGP_PE inicia, LARES_INSTRUCTOR graba decisión

INSTRUCCIÓN
  Actor: LARES_INSTRUCTOR
  Acciones: Segunda entrevista (cita + firma biométrica), solicitud información adicional,
             trámite de audiencia, asignación etiquetas, bloqueo expediente,
             elaboración propuesta resolución + elevación a CIAR

CIAR
  Actores: LARES_MIEMBRO_CIAR_REVISOR / LARES_MIEMBRO_CIAR_DECISOR
  Acciones: Registro asistencia, revisión expedientes, comentarios/alegaciones,
             lectura acta, celebración sesión, cierre

RESOLUCIÓN Y TERMINACIÓN
  Actor: LARES_INSTRUCTOR / LARES_SUPERVISOR
  Acciones: Firma resolución (biométrica o portafirmas), notificación Notifica/TEU/BOE,
             archivo expediente

ALERTAS PEMA (paralelo a todo el flujo)
  Actor: LARES-ALERTAS (automático) → visible en LARES_SUPERVISOR / LARES_INSTRUCTOR
  Monitoriza: Deadline 6w admin / 12w total / 16w excepcional (APR Art.43)
```

---

## 8. Acciones Masivas (Módulo características avanzadas)

| Acción masiva | Actor | Descripción |
|---------------|-------|-------------|
| Asignación múltiple a Instructor | LARES_SUPERVISOR | Reasignar lote de expedientes a un Instructor |
| Carga informe ACNUR masivo | LARES_SUPERVISOR / LARES_INSTRUCTOR | Subir informe ACNUR a varios expedientes |
| Generación masiva propuesta resolución + elevación CIAR | LARES_SUPERVISOR / LARES_INSTRUCTOR | Elevar conjunto de expedientes a CIAR en un solo paso |
| Revisión acciones masivas | LARES_SUPERVISOR | Auditoría de acciones masivas realizadas |

---

## 9. Módulo de Inteligencia Artificial

Según el Manual de Usuario (cap. 17.3 a 17.5), LARES incorpora módulos IA:

| Módulo IA | Funcionalidad |
|-----------|---------------|
| **Similitudes entre solicitantes** | Detección de posibles duplicados por similitud de datos biométricos/filiación |
| **Detección mafia/fraude** | Alertas de posibles casos de fraude o redes organizadas (múltiples solicitantes con patrones similares) |
| **Módulo I.A. expedientes** | Accesible desde listado de expedientes; análisis automático de contenido del expediente |

---

*Fuentes: MIR-LARES-DSI-ARQUITECTURA v1.10, MIR-LARES-MANUAL_USUARIO v1.7, Metodología Ágil LARES v1.0.0*
*Contexto normativo: APR Reglamento UE 2024/1348 (PEMA), vigencia plena 12 junio 2026*
