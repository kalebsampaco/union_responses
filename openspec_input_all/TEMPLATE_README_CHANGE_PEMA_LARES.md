# integrar-contexto-pema-lares

## Objetivo
Incorporar el contexto funcional y técnico PEMA_LARES para asegurar trazabilidad entre negocio, API, datos y reglas.

## Alcance
- Definir el baseline de contexto para posteriores cambios en Front y Back.
- Establecer fuentes oficiales de referencia para decisiones de diseño y validación.
- Documentar criterios de aceptación verificables.

## Fuentes de contexto
- pema_lares_openapi.yaml
- pema_lares_ddl.sql
- pema_lares_rules.yaml
- pema_lares_perfiles_roles.md
- .notebook/tmp (evidencia y trazabilidad de extracción del manual)

## Qué debe quedar trazado
- Pantalla Front -> Endpoint Back -> Regla de negocio -> Tabla
- Casos de uso PI críticos con su regla asociada.
- Alertas y acciones masivas vinculadas a sus contratos y persistencia.

## Criterios de aceptación
1. Existe una lista explícita de fuentes de contexto dentro del change.
2. Se documenta la matriz de trazabilidad mínima Front/Back para los flujos críticos.
3. Se identifican brechas entre código actual y contexto PEMA_LARES.
4. El change valida sin errores con `openspec validate --all --strict`.

## Supuestos
- Los archivos pema_lares son la fuente vigente para este baseline.
- El contexto de .notebook/tmp se usa solo como respaldo trazable.

## Fuera de alcance
- Refactor técnico completo de Front o Back.
- Cambios de infraestructura no relacionados con trazabilidad funcional.

## Plan de trabajo
1. Registrar fuentes de contexto.
2. Mapear entidades y reglas principales.
3. Levantar brechas por proyecto (Front/Back).
4. Validar y cerrar baseline.

## Riesgos y mitigación
- Riesgo: diferencias entre implementación y documentación.
  Mitigación: dejar cada brecha con evidencia (archivo/flujo/regla).
- Riesgo: ambigüedad de reglas.
  Mitigación: priorizar reglas en pema_lares_rules.yaml y contratos en OpenAPI.

## Evidencia de validación
- Comando: `openspec validate --all --strict`
- Resultado esperado: validación completa sin errores.
