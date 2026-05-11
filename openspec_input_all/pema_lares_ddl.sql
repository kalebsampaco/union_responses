-- =======================================================
-- DDL: LARES-PEMA España  v1.0.0
-- Jurisdicción: ES | Marco normativo: PEMA (UE 2024)
-- Plena aplicación a solicitudes formalizadas desde 12-jun-2026
-- =======================================================

-- -------------------------------------------------------
-- ENUMERACIONES / DOMINIOS
-- -------------------------------------------------------
CREATE TYPE tipo_expediente         AS ENUM ('PI','AP','DU');
CREATE TYPE tipo_solicitud          AS ENUM ('primera','posterior','alegacion_adicional');
CREATE TYPE version_flujo           AS ENUM ('PREPEMA','POSTPEMA-v20260612');
CREATE TYPE tipo_procedimiento      AS ENUM ('examen','acelerado','frontera');
CREATE TYPE fase_procedimiento      AS ENUM (
    'TRIAGE','FORMULACION','REGISTRO','FORMALIZACION',
    'INSTRUCCION','ADMISIBILIDAD','RESOLUCION','NOTIFICACION','RECURSO','CERRADO'
);
CREATE TYPE sentido_decision        AS ENUM (
    'favorable_refugio','favorable_subsidiaria',
    'denegatoria','inadmisible','archivo'
);
CREATE TYPE tipo_entrevista         AS ENUM ('formalizacion','instruccion','dublin');
CREATE TYPE tipo_retirada           AS ENUM ('explicita','implicita');
CREATE TYPE tipo_ubicacion          AS ENUM (
    'aeropuerto','puerto','paso_terrestre',
    'centro_acogida','CIE','domicilio_particular','otros'
);
CREATE TYPE estado_dublin           AS ENUM (
    'pendiente','responsable_es','traslado_autorizado',
    'traslado_ejecutado','somos_responsables'
);
CREATE TYPE lugar_formulacion       AS ENUM (
    'territorio','puesto_fronterizo','SAR',
    'cruce_no_autorizado','aeropuerto','puerto'
);
CREATE TYPE sexo                    AS ENUM ('masculino','femenino','desconocido');

-- -------------------------------------------------------
-- SOLICITANTES
-- -------------------------------------------------------
CREATE TABLE pema_solicitante (
    applicant_id            UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    nombre                  VARCHAR(255)    NOT NULL,
    apellidos               VARCHAR(255),
    fecha_nacimiento        DATE,
    sexo                    sexo,
    nacionalidad            CHAR(2),           -- ISO 3166-1 alpha-2
    alega_apatrida          BOOLEAN         NOT NULL DEFAULT FALSE,
    mena_flag               BOOLEAN         NOT NULL DEFAULT FALSE,
    lugar_formulacion       lugar_formulacion,
    entrada_autorizada      BOOLEAN,
    pertenece_20pct         BOOLEAN,           -- calculado a partir de tasa de reconocimiento
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_solicitante_nacionalidad ON pema_solicitante(nacionalidad);
CREATE INDEX idx_solicitante_mena         ON pema_solicitante(mena_flag) WHERE mena_flag = TRUE;

-- -------------------------------------------------------
-- VULNERABILIDAD
-- -------------------------------------------------------
CREATE TABLE pema_vulnerabilidad (
    vulnerabilidad_id       UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    applicant_id            UUID            NOT NULL REFERENCES pema_solicitante(applicant_id),
    triaje_realizado        BOOLEAN         NOT NULL DEFAULT FALSE,
    evaluacion_realizada    BOOLEAN         NOT NULL DEFAULT FALSE,
    vulnerabilidades        TEXT[],            -- array de valores del enum
    garantias_aplicadas     TEXT[],
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX idx_vulnerabilidad_applicant ON pema_vulnerabilidad(applicant_id);

-- -------------------------------------------------------
-- UBICACIONES (histórico)
-- -------------------------------------------------------
CREATE TABLE pema_ubicacion (
    ubicacion_id            UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    applicant_id            UUID            NOT NULL REFERENCES pema_solicitante(applicant_id),
    tipo                    tipo_ubicacion  NOT NULL,
    descripcion             TEXT,
    codigo_centro           VARCHAR(50),
    fecha_inicio            TIMESTAMPTZ     NOT NULL,
    fecha_fin               TIMESTAMPTZ,
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_ubicacion_applicant   ON pema_ubicacion(applicant_id);
CREATE INDEX idx_ubicacion_activa      ON pema_ubicacion(applicant_id) WHERE fecha_fin IS NULL;

-- -------------------------------------------------------
-- EXPEDIENTES
-- -------------------------------------------------------
CREATE TABLE pema_expediente (
    case_id                 UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    codigo_expediente       VARCHAR(80)     NOT NULL UNIQUE,
    -- Formato: ES_<Organo>_<AAAA>_EXP_<Area><Tipo><AAAAMMDD><Pais><Prov><Seq>
    applicant_id            UUID            NOT NULL REFERENCES pema_solicitante(applicant_id),
    tipo_expediente         tipo_expediente NOT NULL,
    tipo_solicitud          tipo_solicitud  NOT NULL,
    version_flujo           version_flujo   NOT NULL,
    procedimiento           tipo_procedimiento,
    fase                    fase_procedimiento NOT NULL DEFAULT 'TRIAGE',
    sentido_decision        sentido_decision,
    validado                BOOLEAN         NOT NULL DEFAULT FALSE,
    prioridad               BOOLEAN         NOT NULL DEFAULT FALSE,
    motivo_prioridad        TEXT,
    derecho_permanencia_admin           BOOLEAN,
    derecho_permanencia_post_negativa   BOOLEAN,
    expediente_alegado_id   UUID            REFERENCES pema_expediente(case_id),
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_expediente_applicant   ON pema_expediente(applicant_id);
CREATE INDEX idx_expediente_procedimiento ON pema_expediente(procedimiento);
CREATE INDEX idx_expediente_fase        ON pema_expediente(fase);
CREATE INDEX idx_expediente_prioridad   ON pema_expediente(prioridad) WHERE prioridad = TRUE;
CREATE INDEX idx_expediente_validado    ON pema_expediente(validado) WHERE validado = FALSE;

-- -------------------------------------------------------
-- HISTORIAL DE PROCEDIMIENTO (cambios durante ciclo de vida)
-- -------------------------------------------------------
CREATE TABLE pema_historial_procedimiento (
    historial_id            UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    case_id                 UUID            NOT NULL REFERENCES pema_expediente(case_id),
    procedimiento_desde     tipo_procedimiento,
    procedimiento_hacia     tipo_procedimiento NOT NULL,
    motivo_cambio           TEXT            NOT NULL,
    actor                   VARCHAR(255),
    fecha_cambio            TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_historial_proc_case ON pema_historial_procedimiento(case_id);

-- -------------------------------------------------------
-- MOTIVOS DE PROCEDIMIENTO (acelerado / frontera)
-- -------------------------------------------------------
CREATE TABLE pema_motivo_procedimiento (
    motivo_id               UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    case_id                 UUID            NOT NULL REFERENCES pema_expediente(case_id),
    tipo_procedimiento      tipo_procedimiento NOT NULL,
    motivo_codigo           VARCHAR(80)     NOT NULL,
    excepcion_por_cupo      BOOLEAN         NOT NULL DEFAULT FALSE,
    activo                  BOOLEAN         NOT NULL DEFAULT TRUE,
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_motivo_case ON pema_motivo_procedimiento(case_id);

-- -------------------------------------------------------
-- RETIRADAS
-- -------------------------------------------------------
CREATE TABLE pema_retirada (
    retirada_id             UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    case_id                 UUID            NOT NULL REFERENCES pema_expediente(case_id),
    tipo                    tipo_retirada   NOT NULL,
    razon_legal             TEXT            NOT NULL,
    fase_ocurrencia         fase_procedimiento,
    fecha_ocurrencia        TIMESTAMPTZ     NOT NULL,
    recurso_interpuesto     BOOLEAN         NOT NULL DEFAULT FALSE,
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_retirada_case ON pema_retirada(case_id);

-- -------------------------------------------------------
-- ENTREVISTAS
-- -------------------------------------------------------
CREATE TABLE pema_entrevista (
    interview_id            UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    case_id                 UUID            NOT NULL REFERENCES pema_expediente(case_id),
    tipo_entrevista         tipo_entrevista NOT NULL,
    fecha_realizacion       TIMESTAMPTZ,
    realizada               BOOLEAN         NOT NULL DEFAULT TRUE,
    motivo_no_entrevista    VARCHAR(100),
    asistentes              TEXT[],
    solicitante_firma_acta  BOOLEAN,
    motivo_no_firma         TEXT,
    audio_adjunto           BOOLEAN         NOT NULL DEFAULT FALSE,
    informe_adjunto         BOOLEAN         NOT NULL DEFAULT FALSE,
    transcripcion_adjunta   BOOLEAN         NOT NULL DEFAULT FALSE,
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_entrevista_case ON pema_entrevista(case_id);

-- -------------------------------------------------------
-- DOCUMENTOS DE ENTREVISTA
-- -------------------------------------------------------
CREATE TABLE pema_entrevista_documento (
    doc_id                  UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    interview_id            UUID            NOT NULL REFERENCES pema_entrevista(interview_id),
    tipo                    VARCHAR(20)     NOT NULL CHECK (tipo IN ('audio','informe','transcripcion')),
    nombre_fichero          VARCHAR(500)    NOT NULL,
    storage_ref             TEXT            NOT NULL,
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_entrevista_doc ON pema_entrevista_documento(interview_id);

-- -------------------------------------------------------
-- PROCEDIMIENTO FRONTERIZO - CONTROL DE PLAZOS
-- -------------------------------------------------------
CREATE TABLE pema_frontera_plazos (
    border_id               UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    case_id                 UUID            NOT NULL UNIQUE REFERENCES pema_expediente(case_id),
    fecha_registro          TIMESTAMPTZ     NOT NULL,
    -- Plazos calculados
    deadline_admin_6w       TIMESTAMPTZ     GENERATED ALWAYS AS (fecha_registro + INTERVAL '6 weeks') STORED,
    deadline_total_12w      TIMESTAMPTZ     GENERATED ALWAYS AS (fecha_registro + INTERVAL '12 weeks') STORED,
    deadline_total_16w      TIMESTAMPTZ     GENERATED ALWAYS AS (fecha_registro + INTERVAL '16 weeks') STORED,
    -- Estado
    reubicacion_aplicable   BOOLEAN         NOT NULL DEFAULT FALSE,
    resolucion_admin_dictada BOOLEAN        NOT NULL DEFAULT FALSE,
    sentencia_primera_instancia BOOLEAN    NOT NULL DEFAULT FALSE,
    entrada_territorio_autorizada BOOLEAN  NOT NULL DEFAULT FALSE,
    motivo_entrada_territorio TEXT,
    nuevo_procedimiento_tras_entrada tipo_procedimiento,
    fecha_entrada_territorio TIMESTAMPTZ,
    alerta_6w_emitida       BOOLEAN         NOT NULL DEFAULT FALSE,
    alerta_12w_emitida      BOOLEAN         NOT NULL DEFAULT FALSE,
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

-- Vista auxiliar para estados de alerta activa
CREATE VIEW v_frontera_alertas AS
SELECT
    fp.case_id,
    fp.deadline_admin_6w,
    fp.deadline_total_12w,
    fp.deadline_total_16w,
    fp.reubicacion_aplicable,
    CASE WHEN NOT fp.reubicacion_aplicable THEN fp.deadline_total_12w
         ELSE fp.deadline_total_16w END AS deadline_total_efectivo,
    (NOW() >= fp.deadline_admin_6w - INTERVAL '7 days'
     AND NOT fp.resolucion_admin_dictada) AS alerta_6w,
    (NOW() >= CASE WHEN NOT fp.reubicacion_aplicable THEN fp.deadline_total_12w
                   ELSE fp.deadline_total_16w END - INTERVAL '7 days'
     AND NOT fp.sentencia_primera_instancia) AS alerta_total
FROM pema_frontera_plazos fp
WHERE fp.entrada_territorio_autorizada = FALSE;

-- -------------------------------------------------------
-- DUBLÍN
-- -------------------------------------------------------
CREATE TABLE pema_dublin_link (
    dublin_id               UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    case_id                 UUID            NOT NULL UNIQUE REFERENCES pema_expediente(case_id),
    hit_flag                BOOLEAN         NOT NULL DEFAULT FALSE,
    estado_responsable      CHAR(2),           -- ISO estado miembro responsable
    estado_dublin           estado_dublin   NOT NULL DEFAULT 'pendiente',
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

-- -------------------------------------------------------
-- CAPACIDAD ADECUADA (snapshot diario)
-- -------------------------------------------------------
CREATE TABLE pema_capacidad_adecuada (
    capacidad_id            UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    fecha_snapshot          DATE            NOT NULL UNIQUE,
    capacidad_total         INTEGER         NOT NULL DEFAULT 3301,
    personas_frontera_asilo INTEGER         NOT NULL DEFAULT 0,
    personas_frontera_retorno INTEGER       NOT NULL DEFAULT 0,
    total_actual            INTEGER         GENERATED ALWAYS AS (personas_frontera_asilo + personas_frontera_retorno) STORED,
    umbral_superado         BOOLEAN         GENERATED ALWAYS AS (
        (personas_frontera_asilo + personas_frontera_retorno) >= capacidad_total
    ) STORED,
    notificacion_comision_enviada BOOLEAN   NOT NULL DEFAULT FALSE,
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_capacidad_fecha ON pema_capacidad_adecuada(fecha_snapshot DESC);

-- -------------------------------------------------------
-- CUPO ANUAL FRONTERA
-- -------------------------------------------------------
CREATE TABLE pema_cupo_frontera (
    cupo_id                 UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    periodo_inicio          DATE            NOT NULL,
    periodo_fin             DATE            NOT NULL,
    cupo_maximo             INTEGER         NOT NULL,
    contador_actual         INTEGER         NOT NULL DEFAULT 0,
    nuevo_procedimiento_exceso tipo_procedimiento NOT NULL DEFAULT 'acelerado',
    autorizado_por_comision BOOLEAN         NOT NULL DEFAULT FALSE,
    fecha_autorizacion      DATE,
    referencia_acto_comision TEXT,
    CONSTRAINT ck_cupo_periodo CHECK (periodo_fin > periodo_inicio)
);

-- -------------------------------------------------------
-- INDICADOR MENSUAL DE RETIRADAS
-- -------------------------------------------------------
CREATE TABLE pema_indicador_retiradas (
    indicador_id            UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    mes                     CHAR(7)         NOT NULL UNIQUE,  -- formato YYYY-MM
    total_retiradas         INTEGER         NOT NULL DEFAULT 0,
    explicitas              INTEGER         NOT NULL DEFAULT 0,
    implicitas              INTEGER         NOT NULL DEFAULT 0,
    con_recurso             INTEGER         NOT NULL DEFAULT 0,
    generado_at             TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

-- -------------------------------------------------------
-- REPORTING COMISION
-- -------------------------------------------------------
CREATE TABLE pema_reporte_comision (
    reporte_id              UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    tipo                    VARCHAR(50)     NOT NULL
                                            CHECK (tipo IN ('capacidad_adecuada','cupo_maximo','mensual_activo')),
    periodo_inicio          DATE,
    periodo_fin             DATE,
    datos_json              JSONB,
    exportable_url          TEXT,
    enviado                 BOOLEAN         NOT NULL DEFAULT FALSE,
    fecha_envio             TIMESTAMPTZ,
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

-- -------------------------------------------------------
-- AUDITORÍA GENERAL DE CAMBIOS
-- -------------------------------------------------------
CREATE TABLE pema_audit_log (
    audit_id                UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    tabla                   VARCHAR(80)     NOT NULL,
    registro_id             UUID            NOT NULL,
    operacion               VARCHAR(10)     NOT NULL CHECK (operacion IN ('INSERT','UPDATE','DELETE')),
    campo                   VARCHAR(80),
    valor_anterior          TEXT,
    valor_nuevo             TEXT,
    actor                   VARCHAR(255),
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_audit_tabla_registro ON pema_audit_log(tabla, registro_id);
CREATE INDEX idx_audit_fecha          ON pema_audit_log(created_at DESC);

-- -------------------------------------------------------
-- TABLA DE DOMINIO: MOTIVOS (parametrizable por superadmin)
-- -------------------------------------------------------
CREATE TABLE pema_cat_motivo_procedimiento (
    motivo_codigo           VARCHAR(80)     PRIMARY KEY,
    descripcion             TEXT            NOT NULL,
    tipo_procedimiento      tipo_procedimiento NOT NULL,
    excepcion_por_cupo      BOOLEAN         NOT NULL DEFAULT FALSE,
    aplica_mena             BOOLEAN         NOT NULL DEFAULT FALSE,
    activo                  BOOLEAN         NOT NULL DEFAULT TRUE
);

-- Seed inicial de motivos
INSERT INTO pema_cat_motivo_procedimiento
    (motivo_codigo, descripcion, tipo_procedimiento, excepcion_por_cupo, aplica_mena)
VALUES
    ('cuestiones_no_relacionadas','Plantea cuestiones no relacionadas con los requisitos','acelerado',FALSE,FALSE),
    ('alegaciones_incoherentes','Alegaciones incoherentes, falsas o contradictorias','acelerado',FALSE,FALSE),
    ('informacion_falsa_documentos','Información falsa u omisión de documentos relevantes','acelerado',FALSE,FALSE),
    ('retrasar_retorno','Solicitud con única intención de retrasar retorno','acelerado',FALSE,FALSE),
    ('tercer_pais_seguro','País de origen considerado tercer país seguro','acelerado',FALSE,FALSE),
    ('seguridad_nacional_orden_publico','Peligro para seguridad nacional u orden público','acelerado',FALSE,TRUE),
    ('solicitud_posterior_no_inadmisible','Solicitud posterior no inadmisible','acelerado',FALSE,FALSE),
    ('entrada_estancia_ilegal','Entrada o estancia ilegal sin razón válida','acelerado',FALSE,FALSE),
    ('entrada_estancia_legal','Entrada legal sin formular a la mayor brevedad','acelerado',FALSE,FALSE),
    ('nacionalidad_20pct','Nacionalidad con tasa de reconocimiento igual o inferior al 20%','acelerado',FALSE,FALSE),
    -- frontera
    ('cuestiones_no_relacionadas_f','Plantea cuestiones no relacionadas con los requisitos','frontera',FALSE,FALSE),
    ('alegaciones_incoherentes_f','Alegaciones incoherentes, falsas o contradictorias','frontera',FALSE,FALSE),
    ('informacion_falsa_documentos_f','Información falsa u omisión de documentos relevantes','frontera',TRUE,FALSE),
    ('retrasar_retorno_f','Solicitud con única intención de retrasar retorno','frontera',FALSE,FALSE),
    ('tercer_pais_seguro_f','País de origen considerado tercer país seguro','frontera',FALSE,FALSE),
    ('seguridad_nacional_orden_publico_f','Peligro para seguridad nacional u orden público','frontera',FALSE,TRUE),
    ('solicitud_posterior_no_inadmisible_f','Solicitud posterior no inadmisible','frontera',FALSE,FALSE),
    ('nacionalidad_20pct_f','Nacionalidad con tasa de reconocimiento igual o inferior al 20%','frontera',TRUE,FALSE);

-- Seed inicial cupo anual (periodos transitorios PEMA)
INSERT INTO pema_cupo_frontera (periodo_inicio, periodo_fin, cupo_maximo)
VALUES
    ('2026-06-12', '2027-06-12', 6602),
    ('2027-06-13', '2027-10-14', 9903);

-- =======================================================
-- EXTENSIÓN v1.1.0 – Perfiles, Alertas PEMA y Módulos IA
-- Fuente: MIR-LARES-MANUAL_USUARIO v1.7, Metodología Ágil v1.0.0
-- =======================================================

-- -------------------------------------------------------
-- PERFILES DE USUARIO (catálogo GEIDI)
-- -------------------------------------------------------
CREATE TABLE pema_cat_perfil (
    perfil_id               SERIAL          PRIMARY KEY,
    codigo_geidi            VARCHAR(80)     NOT NULL UNIQUE,
    nombre_funcional        VARCHAR(255)    NOT NULL,
    grupo                   VARCHAR(50)     NOT NULL CHECK (grupo IN ('ejecutor_supervisor','participante')),
    organismo               VARCHAR(100)    NOT NULL,
    descripcion             TEXT,
    puede_alta_solicitud    BOOLEAN         NOT NULL DEFAULT FALSE,
    puede_tramitar          BOOLEAN         NOT NULL DEFAULT FALSE,
    puede_supervisar        BOOLEAN         NOT NULL DEFAULT FALSE,
    puede_gestionar_ciar    BOOLEAN         NOT NULL DEFAULT FALSE,
    puede_gestionar_plantillas BOOLEAN      NOT NULL DEFAULT FALSE,
    activo                  BOOLEAN         NOT NULL DEFAULT TRUE
);

-- Seeds de perfiles
INSERT INTO pema_cat_perfil
    (codigo_geidi, nombre_funcional, grupo, organismo,
     puede_alta_solicitud, puede_tramitar, puede_supervisar, puede_gestionar_ciar, puede_gestionar_plantillas)
VALUES
    ('LARES_DGP_PI','Oficial DGP – PI Territorio','ejecutor_supervisor','CNP/DGP',TRUE,FALSE,FALSE,FALSE,FALSE),
    ('LARES_DGP_PE','Oficial DGP – PI Frontera/CIE','ejecutor_supervisor','CNP/DGP',TRUE,FALSE,FALSE,FALSE,FALSE),
    ('LARES_SUPERVISOR','Supervisor OAR Territorio','ejecutor_supervisor','SGPI',TRUE,TRUE,TRUE,FALSE,TRUE),
    ('LARES_SUPERVISOR_PE','Supervisor OAR Frontera/CIE','ejecutor_supervisor','SGPI',TRUE,TRUE,TRUE,FALSE,TRUE),
    ('LARES_INSTRUCTOR','Instructor PI','ejecutor_supervisor','SGPI',TRUE,TRUE,FALSE,FALSE,TRUE),
    ('LARES_GESTION_ADMINISTRATIVA_PE','Gestión Administrativa Frontera/CIE','ejecutor_supervisor','SGPI',TRUE,FALSE,TRUE,FALSE,FALSE),
    ('LARES_INST_PENITENCIARIAS','Instituciones Penitenciarias','participante','MITRAMISS',FALSE,FALSE,FALSE,FALSE,FALSE),
    ('LARES_MIEMBRO_CIAR_REVISOR','Miembro CIAR Revisor','participante','CIAR',FALSE,FALSE,FALSE,TRUE,FALSE),
    ('LARES_MIEMBRO_CIAR_DECISOR','Miembro CIAR Decisor','participante','CIAR',FALSE,FALSE,FALSE,TRUE,FALSE),
    ('LARES_MAE','Representante MAEC','participante','MAEC',FALSE,FALSE,FALSE,FALSE,FALSE),
    ('LARES_ACNUR','Representante ACNUR','participante','ACNUR',FALSE,FALSE,FALSE,FALSE,FALSE);

-- -------------------------------------------------------
-- ASIGNACIÓN USUARIO-PERFIL (gestión en GEIDI, replicada en LARES)
-- -------------------------------------------------------
CREATE TABLE pema_usuario_perfil (
    usuario_perfil_id       UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    usuario_id              VARCHAR(255)    NOT NULL,    -- ID del usuario en GEIDI/LDAP
    perfil_id               INTEGER         NOT NULL REFERENCES pema_cat_perfil(perfil_id),
    fecha_alta              TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    fecha_baja              TIMESTAMPTZ,
    activo                  BOOLEAN         NOT NULL DEFAULT TRUE
);

CREATE INDEX idx_usuario_perfil_usuario ON pema_usuario_perfil(usuario_id) WHERE activo = TRUE;

-- -------------------------------------------------------
-- ALERTAS DE PLAZOS PEMA (microservicio LARES-ALERTAS)
-- -------------------------------------------------------
CREATE TYPE tipo_alerta AS ENUM (
    'deadline_admision_territorio', -- 1 mes desde presentación (plazo Territorio)
    'deadline_admision_frontera_cie',-- 96 horas desde presentación (Frontera/CIE)
    'deadline_admin_6w',            -- APR Art.43 plazo admin 6 semanas
    'deadline_total_12w',           -- APR plazo ordinario 12 semanas
    'deadline_total_16w',           -- APR plazo excepcional 16 semanas
    'reexamen_fuera_plazo',         -- > 2 días hábiles desde solicitud reexamen
    'plazo_reexamen_expirado',      -- solicitante ya no puede pedir reexamen
    'solicitud_urgente_cie',        -- Solicitud en CIE/frontera (urgente por defecto)
    'solicitud_urgente_manual'      -- Urgencia marcada manualmente
);

CREATE TYPE estado_alerta AS ENUM ('pendiente','leida','resuelta','escalada');

CREATE TABLE pema_alerta (
    alerta_id               UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    expediente_id           UUID            REFERENCES pema_expediente(expediente_id),
    applicant_id            UUID            REFERENCES pema_solicitante(applicant_id),
    tipo_alerta             tipo_alerta     NOT NULL,
    prioridad               VARCHAR(10)     NOT NULL DEFAULT 'normal'
                                            CHECK (prioridad IN ('urgente', 'normal')),
    titulo                  VARCHAR(500),              -- texto corto del título de la alerta
    estado                  estado_alerta   NOT NULL DEFAULT 'pendiente',
    fecha_trigger           TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    fecha_limite            TIMESTAMPTZ,               -- fecha a la que vence el plazo
    dias_restantes          INTEGER GENERATED ALWAYS AS (
                                EXTRACT(DAY FROM (fecha_limite - NOW()))::INTEGER
                            ) STORED,
    perfil_destinatario     VARCHAR(80)     REFERENCES pema_cat_perfil(codigo_geidi),
    mensaje                 TEXT,                      -- detalle descriptivo de la alerta
    accion_requerida        TEXT,                      -- qué debe hacer el usuario (o 'Ninguna')
    leida_por               VARCHAR(255),              -- usuario_id que la leyó
    leida_en                TIMESTAMPTZ,
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_alerta_expediente ON pema_alerta(expediente_id) WHERE estado = 'pendiente';
CREATE INDEX idx_alerta_tipo_estado ON pema_alerta(tipo_alerta, estado);

-- Vista de alertas activas por perfil
CREATE OR REPLACE VIEW v_alertas_activas AS
SELECT
    a.alerta_id,
    a.expediente_id,
    e.codigo_expediente,
    s.nombre || ' ' || COALESCE(s.apellidos,'') AS solicitante,
    a.tipo_alerta,
    a.fecha_limite,
    a.dias_restantes,
    a.perfil_destinatario,
    a.mensaje,
    a.estado
FROM pema_alerta a
LEFT JOIN pema_expediente e ON e.expediente_id = a.expediente_id
LEFT JOIN pema_solicitante s ON s.applicant_id = a.applicant_id
WHERE a.estado = 'pendiente'
ORDER BY a.dias_restantes ASC NULLS LAST;

-- -------------------------------------------------------
-- SIMILITUDES IA (microservicio LARES – módulo IA)
-- -------------------------------------------------------
CREATE TYPE tipo_similitud AS ENUM ('duplicado_posible','mafia_fraude','biometria');
CREATE TYPE estado_similitud AS ENUM ('pendiente_revision','confirmada','descartada');

CREATE TABLE pema_similitud (
    similitud_id            UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    applicant_id_a          UUID            NOT NULL REFERENCES pema_solicitante(applicant_id),
    applicant_id_b          UUID            NOT NULL REFERENCES pema_solicitante(applicant_id),
    tipo_similitud          tipo_similitud  NOT NULL,
    score_similitud         NUMERIC(5,4)    NOT NULL CHECK (score_similitud BETWEEN 0 AND 1),  -- score combinado
    score_similitud_datos   NUMERIC(5,4)    CHECK (score_similitud_datos BETWEEN 0 AND 1),     -- % datos filiación/expediente
    score_similitud_entrevista NUMERIC(5,4) CHECK (score_similitud_entrevista BETWEEN 0 AND 1),-- % texto relato entrevista
    umbral_pct              NUMERIC(5,4),              -- umbral vigente cuando se calculó (configurable por admin)
    estado                  estado_similitud NOT NULL DEFAULT 'pendiente_revision',
    campos_similares        TEXT[],
    descartada_por_usuario  BOOLEAN         NOT NULL DEFAULT FALSE,  -- usuario confirmó/descartó
    revisado_por            VARCHAR(255),
    revisado_en             TIMESTAMPTZ,
    notas                   TEXT,
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_similitud_applicant_a ON pema_similitud(applicant_id_a);
CREATE INDEX idx_similitud_applicant_b ON pema_similitud(applicant_id_b);
CREATE INDEX idx_similitud_estado ON pema_similitud(estado) WHERE estado = 'pendiente_revision';

-- -------------------------------------------------------
-- CASOS MAFIA / FRAUDE (módulo IA avanzado)
-- -------------------------------------------------------
CREATE TABLE pema_caso_fraude (
    caso_id                 UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    descripcion             TEXT            NOT NULL,
    expedientes_ids         UUID[],
    applicants_ids          UUID[],
    score_fraude            NUMERIC(5,4)    NOT NULL,
    estado                  VARCHAR(30)     NOT NULL DEFAULT 'pendiente_revision'
                                            CHECK (estado IN ('pendiente_revision','confirmado','descartado')),
    revisado_por            VARCHAR(255),
    revisado_en             TIMESTAMPTZ,
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

-- -------------------------------------------------------
-- ACCIONES MASIVAS (módulo características avanzadas)
-- -------------------------------------------------------
-- Solo 3 tipos reales de acción masiva (Manual v1.7 – sección 17.2)
-- 'propuesta_resolucion_ciar' cubre tanto la generación del documento como la elevación a CIAR
CREATE TYPE tipo_accion_masiva AS ENUM (
    'asignacion_instructor',         -- Supervisor: reasignar expedientes a otro Instructor
    'carga_informe_acnur',           -- Instructor: cargar mismo informe ACNUR a varios expedientes
    'propuesta_resolucion_ciar'      -- Instructor: generar propuesta de resolución + elevar a CIAR
);

CREATE TABLE pema_accion_masiva (
    accion_masiva_id        UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    tipo_accion             tipo_accion_masiva NOT NULL,
    expedientes_ids         UUID[]          NOT NULL,
    ejecutado_por           VARCHAR(255)    NOT NULL,   -- usuario_id
    perfil_ejecutor         VARCHAR(80)     REFERENCES pema_cat_perfil(codigo_geidi),
    parametros              JSONB,                      -- ej: {"instructor_id": "...", "criterio_ciar": "..."}
    estado                  VARCHAR(30)     NOT NULL DEFAULT 'en_proceso'
                                            CHECK (estado IN ('en_proceso','completada','fallida','parcial')),
    expedientes_ok          UUID[],
    expedientes_error       UUID[],
    iniciada_en             TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    completada_en           TIMESTAMPTZ,
    error_mensaje           TEXT
);

CREATE INDEX idx_accion_masiva_ejecutor ON pema_accion_masiva(ejecutado_por);
CREATE INDEX idx_accion_masiva_estado ON pema_accion_masiva(estado) WHERE estado = 'en_proceso';

-- -------------------------------------------------------
-- CITAS (microservicio LARES-CITAS)
-- -------------------------------------------------------
CREATE TYPE tipo_cita AS ENUM (
    'formulacion',
    'presentacion',
    'segunda_entrevista',
    'reexamen'
);
CREATE TYPE estado_cita AS ENUM (
    'abierta','confirmada','celebrada','cancelada','modificada'
);

CREATE TABLE pema_cita (
    cita_id                 UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    expediente_id           UUID            REFERENCES pema_expediente(expediente_id),
    applicant_id            UUID            NOT NULL REFERENCES pema_solicitante(applicant_id),
    tipo_cita               tipo_cita       NOT NULL,
    fecha_cita              TIMESTAMPTZ     NOT NULL,
    lugar                   VARCHAR(255),
    interprete_requerido    BOOLEAN         NOT NULL DEFAULT FALSE,
    interprete_nombre       VARCHAR(255),
    interprete_proveedor    VARCHAR(255),              -- empresa de interpretación
    interprete_medio        VARCHAR(50),               -- presencial / telefónico / videollamada
    interprete_idioma       VARCHAR(10),
    interprete_dialectos    TEXT[],                    -- uno o varios dialectos adicionales
    estado                  estado_cita     NOT NULL DEFAULT 'abierta',
    notificacion_enviada    BOOLEAN         NOT NULL DEFAULT FALSE,
    notificacion_en         TIMESTAMPTZ,
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_cita_expediente ON pema_cita(expediente_id);
CREATE INDEX idx_cita_fecha ON pema_cita(fecha_cita) WHERE estado IN ('abierta','confirmada');

-- -------------------------------------------------------
-- REEXAMEN (específico frontera/CIE – APR Art.43)
-- -------------------------------------------------------
CREATE TABLE pema_reexamen (
    reexamen_id             UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    expediente_id           UUID            NOT NULL REFERENCES pema_expediente(expediente_id) UNIQUE,
    fecha_inicio_reexamen   TIMESTAMPTZ     NOT NULL,   -- fecha oficial solicitud reexamen
    fecha_firma_manual      TIMESTAMPTZ,                -- si firma manual en lugar de biométrica
    fuera_de_plazo          BOOLEAN         NOT NULL DEFAULT FALSE,
    decision_reexamen       sentido_decision,
    fecha_decision          TIMESTAMPTZ,
    instructor_id           VARCHAR(255),               -- usuario_id LARES_INSTRUCTOR
    created_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

-- deadline: 2 días hábiles desde fecha_inicio_reexamen (validado en aplicación)
COMMENT ON COLUMN pema_reexamen.fuera_de_plazo IS
    'True si la presentación supera 2 días hábiles desde fecha_inicio_reexamen (APR Art.43)';

