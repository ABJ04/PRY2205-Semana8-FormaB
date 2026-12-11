-- PRY2205 - Semana 8 - Forma B
-- Caso DBMS COLLEGE
-- Voy a trabajar en Oracle SQL Developer, ejecutando cada bloque con F5
-- desde la conexión del usuario que corresponda.
-- Script de tablas y datos del AVA:
-- https://ava.duoc.cl/bbcswebdav/xid-9336032_1
-- Las contraseñas se ingresan al ejecutar el primer bloque.

-- CASO 1 - Creación de usuarios y roles
-- Usuario: ADMIN (Cloud) o SYSTEM/SYS (XE, dentro de la PDB)
SET DEFINE ON
SET VERIFY OFF
-- En Oracle XE normalmente se usa USERS y en Cloud DATA.
-- Primero debo confirmar cuál tengo disponible.
ACCEPT ts_datos CHAR DEFAULT USERS PROMPT 'Tablespace de datos [USERS]: '
ACCEPT clave_user1 CHAR PROMPT 'Contrasena nueva para PRY2205_USER1: ' HIDE
ACCEPT clave_user2 CHAR PROMPT 'Contrasena nueva para PRY2205_USER2: ' HIDE

CREATE USER PRY2205_USER1 IDENTIFIED BY "&clave_user1"
    DEFAULT TABLESPACE &ts_datos QUOTA 100M ON &ts_datos;
CREATE USER PRY2205_USER2 IDENTIFIED BY "&clave_user2";
UNDEFINE clave_user1
UNDEFINE clave_user2
UNDEFINE ts_datos
SET DEFINE OFF

CREATE ROLE PRY2205_ROL_D;
CREATE ROLE PRY2205_ROL_P;

-- Les doy permiso a los dos usuarios para que puedan iniciar sesión.
GRANT CREATE SESSION TO PRY2205_USER1;
GRANT CREATE SESSION TO PRY2205_USER2;

-- Al primer rol le doy permisos para crear tablas, vistas y sinónimos.
-- USER1 puede crear índices en sus propias tablas sin otro permiso.
GRANT CREATE TABLE, CREATE VIEW, CREATE SYNONYM, CREATE PUBLIC SYNONYM
    TO PRY2205_ROL_D;
GRANT PRY2205_ROL_D TO PRY2205_USER1;

-- Al segundo rol le doy los permisos que pide el caso para USER2.
-- Más abajo le asigno el acceso a las tablas que necesita.
GRANT CREATE SEQUENCE, CREATE PROCEDURE, CREATE ROLE TO PRY2205_ROL_P;
GRANT PRY2205_ROL_P TO PRY2205_USER2;

-- La idea es que cada usuario tenga solo los permisos que necesita.
-- Con estas consultas puedo revisar los roles y permisos asignados.
SELECT grantee, granted_role
FROM dba_role_privs
WHERE grantee IN ('PRY2205_USER1','PRY2205_USER2')
ORDER BY grantee, granted_role;

SELECT grantee, privilege
FROM dba_sys_privs
WHERE grantee IN ('PRY2205_USER1','PRY2205_USER2',
                  'PRY2205_ROL_D','PRY2205_ROL_P')
ORDER BY grantee, privilege;

-- CASO 1 - Sinónimos y permisos de las tablas
-- Usuario: PRY2205_USER1
SET DEFINE OFF

-- Antes de seguir tengo que ejecutar el script de tablas y datos del AVA
-- con USER1. Con esta consulta reviso que las tablas estén creadas.
SELECT table_name FROM user_tables ORDER BY table_name;

-- Creo sinónimos públicos para que USER2 pueda usar nombres más cortos.
-- Igual tengo que darle permiso para acceder a las tablas.
CREATE PUBLIC SYNONYM BIB_PRESTAMOS FOR PRY2205_USER1.PRESTAMO;
CREATE PUBLIC SYNONYM BIB_EJEMPLARES FOR PRY2205_USER1.EJEMPLAR;
CREATE PUBLIC SYNONYM BIB_LIBROS FOR PRY2205_USER1.LIBRO;
CREATE PUBLIC SYNONYM BIB_ALUMNOS FOR PRY2205_USER1.ALUMNO;
CREATE PUBLIC SYNONYM BIB_CARRERAS FOR PRY2205_USER1.CARRERA;
CREATE PUBLIC SYNONYM BIB_TARIFAS_MULTA FOR PRY2205_USER1.VALOR_MULTA_PRESTAMO;
CREATE PUBLIC SYNONYM BIB_REBAJAS_MULTA FOR PRY2205_USER1.REBAJA_MULTA;
CREATE PUBLIC SYNONYM BIB_DETALLE_MENSUAL FOR PRY2205_USER1.DETALLE_PRESTAMO_MENSUAL;

-- Estos sinónimos privados los voy a usar en la vista del caso 3.
CREATE SYNONYM BIB_D_DETALLE FOR PRY2205_USER1.DETALLE_PRESTAMO_MENSUAL;
CREATE SYNONYM BIB_D_ALUMNOS FOR PRY2205_USER1.ALUMNO;
CREATE SYNONYM BIB_D_CARRERAS FOR PRY2205_USER1.CARRERA;
CREATE SYNONYM BIB_D_PRESTAMOS FOR PRY2205_USER1.PRESTAMO;

-- Le doy al segundo rol acceso de lectura a las tablas del informe.
GRANT SELECT ON PRESTAMO TO PRY2205_ROL_P;
GRANT SELECT ON EJEMPLAR TO PRY2205_ROL_P;
GRANT SELECT ON LIBRO TO PRY2205_ROL_P;
GRANT SELECT ON ALUMNO TO PRY2205_ROL_P;
GRANT SELECT ON CARRERA TO PRY2205_ROL_P;
GRANT SELECT ON VALOR_MULTA_PRESTAMO TO PRY2205_ROL_P;
GRANT SELECT ON REBAJA_MULTA TO PRY2205_ROL_P;
GRANT SELECT, INSERT ON DETALLE_PRESTAMO_MENSUAL TO PRY2205_ROL_P;
-- También necesita INSERT para guardar el detalle mensual.
-- No le doy permiso para modificar ni eliminar los datos existentes.

-- CASO 2 - Detalle mensual de préstamos
-- Usuario: PRY2205_USER2
SET DEFINE OFF

-- Creo la secuencia a partir del último correlativo para no repetir números
-- si ya existen registros en la tabla.
DECLARE
    v_inicio NUMBER;
BEGIN
    SELECT NVL(MAX(correlativo), 0) + 1
      INTO v_inicio
      FROM BIB_DETALLE_MENSUAL;
    EXECUTE IMMEDIATE 'CREATE SEQUENCE SEQ_DET_PRESTAMO_MENSUAL '
        || 'START WITH ' || TO_CHAR(v_inicio, 'FM999999999999990')
        || ' INCREMENT BY 1 NOCYCLE NOCACHE';
END;
/

-- Uso SYSDATE para sacar el mismo mes del año anterior sin poner fechas fijas.
-- La fecha del proceso corresponde al mes y año actual.
-- Solo considero préstamos que ya tienen fecha de devolución.
-- Si el libro se devolvió a tiempo, la multa queda en 0.
-- En la tabla del enunciado el día 3 aparece dos veces y el día 6 no aparece.
-- Para el día 3 uso la multa menor ($2.000) y los días sin tarifa los dejo en 0
-- para revisarlos aparte. El descuento lo saco de la tabla de rebajas.

INSERT INTO BIB_DETALLE_MENSUAL
    (correlativo, fecha_proceso, prestamoid, libro, ejemplarid,
     alumno, carrera, dias_atraso_devolucion, valor_multa)
SELECT SEQ_DET_PRESTAMO_MENSUAL.NEXTVAL AS correlativo,
       TO_CHAR(SYSDATE, 'MM/YYYY') AS fecha_proceso,
       q.prestamoid AS prestamoid,
       q.libro AS libro,
       q.ejemplarid AS ejemplarid,
       q.alumno AS alumno,
       q.carrera AS carrera,
       q.dias_atraso AS dias_atraso_devolucion,
       ROUND(CASE WHEN q.dias_atraso = 0 THEN 0
                  ELSE NVL((SELECT MIN(v.valor_multa)
                            FROM BIB_TARIFAS_MULTA v
                            WHERE q.dias_atraso BETWEEN v.cant_dias_ini
                                                   AND v.cant_dias_ter), 0)
                       * (1 - NVL(q.porc_rebaja, 0) / 100)
             END, 0) AS valor_multa
FROM (
    SELECT p.prestamoid,
           l.nombre_libro AS libro,
           e.ejemplarid,
           TRIM(a.nombre || ' ' || a.apaterno || ' ' || a.amaterno) AS alumno,
           c.descripcion AS carrera,
           GREATEST(TRUNC(p.fecha_entrega) - TRUNC(p.fecha_termino), 0)
               AS dias_atraso,
           r.porc_rebaja_multa AS porc_rebaja
    FROM BIB_PRESTAMOS p
    JOIN BIB_EJEMPLARES e
      ON e.libro_libroid = p.ejemplar_libroid
     AND e.ejemplarid = p.ejemplar_ejemplarid
    JOIN BIB_LIBROS l ON l.libroid = e.libro_libroid
    JOIN BIB_ALUMNOS a ON a.alumnoid = p.alumno_alumnoid
    JOIN BIB_CARRERAS c ON c.carreraid = a.carrera_carreraid
    LEFT JOIN BIB_REBAJAS_MULTA r ON r.carrera_carreraid = c.carreraid
    WHERE p.fecha_inicio >= ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -12)
      AND p.fecha_inicio <  ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -11)
      AND p.fecha_entrega IS NOT NULL
      AND p.fecha_termino IS NOT NULL
) q
WHERE NOT EXISTS (
    SELECT 1 FROM BIB_DETALLE_MENSUAL d
    WHERE d.prestamoid = q.prestamoid
      AND d.fecha_proceso = TO_CHAR(SYSDATE, 'MM/YYYY')
);

COMMIT;

-- Muestro el informe del mes ordenado por correlativo.
SELECT correlativo AS correlativo,
       fecha_proceso AS fecha_proceso,
       prestamoid AS prestamoid,
       libro AS libro,
       ejemplarid AS ejemplarid,
       alumno AS alumno,
       carrera AS carrera,
       dias_atraso_devolucion AS dias_atraso_devolucion,
       valor_multa AS valor_multa
FROM BIB_DETALLE_MENSUAL
WHERE fecha_proceso = TO_CHAR(SYSDATE, 'MM/YYYY')
ORDER BY correlativo;

-- Reviso los préstamos con atraso que no tienen una tarifa asignada.
SELECT d.prestamoid, d.alumno, d.dias_atraso_devolucion
FROM BIB_DETALLE_MENSUAL d
WHERE d.fecha_proceso = TO_CHAR(SYSDATE, 'MM/YYYY')
  AND d.dias_atraso_devolucion > 0
  AND NOT EXISTS (SELECT 1 FROM BIB_TARIFAS_MULTA t
                  WHERE d.dias_atraso_devolucion BETWEEN t.cant_dias_ini
                                                     AND t.cant_dias_ter)
ORDER BY d.prestamoid;

-- Reviso los permisos que tiene el rol P sobre las tablas.
SELECT role, table_name, privilege
FROM role_tab_privs
WHERE role = 'PRY2205_ROL_P'
ORDER BY table_name, privilege;

-- CASO 3.1 - Vista del resumen mensual
-- Usuario: PRY2205_USER1
SET DEFINE OFF

-- Agrupo el detalle mensual por carrera y saco el total de alumnos.
-- Uso DISTINCT con el ID del alumno para no contar dos veces a la misma persona
-- si pidió más de un libro. Para las devoluciones cuento cada préstamo.
-- También sumo las multas del mes y dejo la vista solo para lectura.

CREATE OR REPLACE VIEW VW_RESUMEN_PRESTAMO_MENSUAL AS
SELECT ROW_NUMBER() OVER (ORDER BY x.carrera) AS correlativo,
       x.fecha_proceso AS fecha_proceso,
       x.carrera AS carrera,
       NVL((SELECT COUNT(*)
            FROM BIB_D_ALUMNOS a
            JOIN BIB_D_CARRERAS c ON c.carreraid = a.carrera_carreraid
            WHERE c.descripcion = x.carrera), 0) AS total_alumnos_carrera,
       x.total_alumnos_solicita_libro AS total_alumnos_solicita_libro,
       x.total_devol_en_plazo AS total_devol_en_plazo,
       x.total_devol_fuera_plazo AS total_devol_fuera_plazo,
       ROUND(x.valor_total_multa, 0) AS valor_total_multa
FROM (
    SELECT d.fecha_proceso,
           d.carrera,
           COUNT(DISTINCT p.alumno_alumnoid) AS total_alumnos_solicita_libro,
           SUM(CASE WHEN d.dias_atraso_devolucion = 0 THEN 1 ELSE 0 END)
               AS total_devol_en_plazo,
           SUM(CASE WHEN d.dias_atraso_devolucion > 0 THEN 1 ELSE 0 END)
               AS total_devol_fuera_plazo,
           SUM(NVL(d.valor_multa, 0)) AS valor_total_multa
    FROM BIB_D_DETALLE d
    JOIN BIB_D_PRESTAMOS p ON p.prestamoid = d.prestamoid
    WHERE d.fecha_proceso = TO_CHAR(SYSDATE, 'MM/YYYY')
    GROUP BY d.fecha_proceso, d.carrera
) x
WITH READ ONLY;

-- Consulto la vista ordenada por nombre de carrera.
SELECT * FROM VW_RESUMEN_PRESTAMO_MENSUAL ORDER BY carrera ASC;

-- CASO 3.2 - Optimización de la vista
-- Usuario: PRY2205_USER1
-- Actualizo las estadísticas antes de revisar el plan.
BEGIN
    DBMS_STATS.GATHER_TABLE_STATS(USER, 'DETALLE_PRESTAMO_MENSUAL', cascade => TRUE);
    DBMS_STATS.GATHER_TABLE_STATS(USER, 'ALUMNO', cascade => TRUE);
    DBMS_STATS.GATHER_TABLE_STATS(USER, 'PRESTAMO', cascade => TRUE);
    DBMS_STATS.GATHER_TABLE_STATS(USER, 'CARRERA', cascade => TRUE);
END;
/

-- Primero reviso los índices que ya tienen las tablas.
SELECT index_name, table_name, column_name, column_position
FROM user_ind_columns
WHERE table_name IN ('DETALLE_PRESTAMO_MENSUAL','ALUMNO','PRESTAMO','CARRERA')
ORDER BY table_name, index_name, column_position;

-- Saco el plan de ejecución antes de crear los índices.
EXPLAIN PLAN SET STATEMENT_ID = 'BIB_ANTES' FOR
SELECT * FROM VW_RESUMEN_PRESTAMO_MENSUAL ORDER BY carrera ASC;

SELECT plan_table_output
FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'BIB_ANTES', 'TYPICAL +PREDICATE'));

-- Creo un índice por fecha de proceso y carrera porque son los campos
-- que uso para filtrar y agrupar. Si ya existe uno equivalente, no lo repito.
DECLARE
    v_existente NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_existente
    FROM user_ind_columns a
    JOIN user_ind_columns b ON b.index_name = a.index_name
    WHERE a.table_name = 'DETALLE_PRESTAMO_MENSUAL'
      AND a.column_position = 1 AND a.column_name = 'FECHA_PROCESO'
      AND b.column_position = 2 AND b.column_name = 'CARRERA';
    IF v_existente = 0 THEN
        EXECUTE IMMEDIATE 'CREATE INDEX IDX_BIB_DET_FECHA_CARRERA '
                          || 'ON DETALLE_PRESTAMO_MENSUAL(FECHA_PROCESO, CARRERA)';
    END IF;
END;
/

-- Creo otro índice por carrera del alumno para ayudar con el conteo,
-- siempre que no exista uno que ya sirva para esto.
DECLARE
    v_existente NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_existente
    FROM user_ind_columns
    WHERE table_name = 'ALUMNO'
      AND column_position = 1 AND column_name = 'CARRERA_CARRERAID';
    IF v_existente = 0 THEN
        EXECUTE IMMEDIATE 'CREATE INDEX IDX_BIB_ALUMNO_CARRERA '
                          || 'ON ALUMNO(CARRERA_CARRERAID)';
    END IF;
END;
/

BEGIN
    DBMS_STATS.GATHER_TABLE_STATS(USER, 'DETALLE_PRESTAMO_MENSUAL', cascade => TRUE);
    DBMS_STATS.GATHER_TABLE_STATS(USER, 'ALUMNO', cascade => TRUE);
END;
/

-- Vuelvo a ejecutar la misma consulta para comparar los dos planes.
EXPLAIN PLAN SET STATEMENT_ID = 'BIB_DESPUES' FOR
SELECT * FROM VW_RESUMEN_PRESTAMO_MENSUAL ORDER BY carrera ASC;

SELECT plan_table_output
FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'BIB_DESPUES', 'TYPICAL +PREDICATE'));

-- Comparo los costos y las filas estimadas de los dos planes.
SELECT statement_id AS etapa, cost AS costo_estimado,
       cardinality AS filas_estimadas, time AS segundos_estimados
FROM plan_table
WHERE id = 0 AND statement_id IN ('BIB_ANTES','BIB_DESPUES')
ORDER BY CASE statement_id WHEN 'BIB_ANTES' THEN 1 ELSE 2 END;

-- Al revisar los resultados tengo que ver si Oracle usa los índices
-- o sigue recorriendo toda la tabla. Si el costo baja, es una señal de mejora,
-- pero no significa que haya medido el tiempo real de ejecución.
-- El resultado depende de los datos que estén cargados en Oracle.
