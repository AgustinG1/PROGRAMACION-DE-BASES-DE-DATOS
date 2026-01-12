SET SERVEROUTPUT ON;

/************************************************************************/
/* CONFIGURACIÓN DE VARIABLES BIND                                       */
/************************************************************************/

-- Caso 1
VAR b_run_cliente VARCHAR2(15);
VAR b_peso_normal NUMBER;
VAR b_peso_extra_1 NUMBER;
VAR b_peso_extra_2 NUMBER;
VAR b_peso_extra_3 NUMBER;
VAR b_tramo_1 NUMBER;
VAR b_tramo_2 NUMBER;

-- Caso 2
VAR b_nro_cliente NUMBER;
VAR b_solic_credito NUMBER;
VAR b_cant_postergar NUMBER;

/************************************************************************/
/* ASIGNACIÓN DE VALORES DE PRUEBA                                       */
/************************************************************************/

EXEC :b_run_cliente := '21.242.003-4';
EXEC :b_peso_normal := 1200;
EXEC :b_peso_extra_1 := 100;
EXEC :b_peso_extra_2 := 300;
EXEC :b_peso_extra_3 := 550;
EXEC :b_tramo_1 := 1000000;
EXEC :b_tramo_2 := 3000000;

EXEC :b_nro_cliente := 5;
EXEC :b_solic_credito := 2001;
EXEC :b_cant_postergar := 2;

/************************************************************************/
/* BLOQUE PL/SQL ÚNICO – CASO 1 Y CASO 2                                 */
/************************************************************************/

DECLARE
  /* ===== VARIABLES CASO 1 ===== */
  v_nro_cliente      CLIENTE.NRO_CLIENTE%TYPE;
  v_nombre_completo  VARCHAR2(120);
  v_tipo_cliente     TIPO_CLIENTE.NOMBRE_TIPO_CLIENTE%TYPE;
  v_monto_total_cred NUMBER := 0;
  v_pesos_totales    NUMBER := 0;
  v_factor_calculo   NUMBER;

  /* ===== VARIABLES CASO 2 ===== */
  v_tipo_credito       CREDITO.NOMBRE_CREDITO%TYPE;
  v_cant_creditos_ano  NUMBER;
  v_num_ultima_cuota   NUMBER;
  v_fecha_venc_ultima  DATE;
  v_valor_ultima_cuota NUMBER;
  v_tasa_interes       NUMBER := 0;
  v_nuevo_valor_cuota  NUMBER;

BEGIN
  /********************************************************************/
  /* CASO 1 – BENEFICIO TODOSUMA                                      */
  /********************************************************************/

  SELECT c.nro_cliente,
         c.pnombre || ' ' || c.snombre || ' ' || c.appaterno || ' ' || c.apmaterno,
         tc.nombre_tipo_cliente
  INTO v_nro_cliente, v_nombre_completo, v_tipo_cliente
  FROM CLIENTE c
  JOIN TIPO_CLIENTE tc ON c.cod_tipo_cliente = tc.cod_tipo_cliente
  WHERE c.run_cliente = :b_run_cliente
    AND (c.pnombre || ' ' || c.snombre || ' ' || c.appaterno || ' ' || c.apmaterno) IN (
        'KAREN SOFIA PRADENAS MANDIOLA',
        'SILVANA MARTINA VALENZUELA DUARTE',
        'DENISSE ALICIA DIAZ MIRANDA',
        'AMANDA ROMINA LIZANA MARAMBIO',
        'LUIS CLAUDIO LUNA JORQUERA'
    );

  SELECT NVL(SUM(monto_solicitado), 0)
  INTO v_monto_total_cred
  FROM CREDITO_CLIENTE
  WHERE nro_cliente = v_nro_cliente
    AND EXTRACT(YEAR FROM fecha_solic_cred) = EXTRACT(YEAR FROM SYSDATE) - 1;

  v_factor_calculo := TRUNC(v_monto_total_cred / 100000);
  v_pesos_totales  := v_factor_calculo * :b_peso_normal;

IF v_tipo_cliente IN ('Trabajador Independiente', 'Trabajadores independientes') THEN  
      IF v_monto_total_cred < :b_tramo_1 THEN
          v_pesos_totales := v_pesos_totales + v_factor_calculo * :b_peso_extra_1;
      ELSIF v_monto_total_cred BETWEEN :b_tramo_1 AND :b_tramo_2 THEN
          v_pesos_totales := v_pesos_totales + v_factor_calculo * :b_peso_extra_2;
      ELSE
          v_pesos_totales := v_pesos_totales + v_factor_calculo * :b_peso_extra_3;
      END IF;
  END IF;

  DELETE FROM CLIENTE_TODOSUMA
  WHERE nro_cliente = v_nro_cliente;

  INSERT INTO CLIENTE_TODOSUMA
  VALUES (
      v_nro_cliente,
      :b_run_cliente,
      v_nombre_completo,
      v_tipo_cliente,
      v_monto_total_cred,
      v_pesos_totales
  );

  DBMS_OUTPUT.PUT_LINE('CASO 1 OK - Cliente: ' || v_nombre_completo);
  DBMS_OUTPUT.PUT_LINE('Pesos Todosuma: ' || v_pesos_totales);

  /********************************************************************/
  /* CASO 2 – POSTERGACIÓN DE CUOTAS                                  */
  /********************************************************************/

  SELECT c.nombre_credito
  INTO v_tipo_credito
  FROM CREDITO_CLIENTE cc
  JOIN CREDITO c ON cc.cod_credito = c.cod_credito
  WHERE cc.nro_solic_credito = :b_solic_credito;

  SELECT COUNT(*)
  INTO v_cant_creditos_ano
  FROM CREDITO_CLIENTE
  WHERE nro_cliente = :b_nro_cliente
    AND EXTRACT(YEAR FROM fecha_solic_cred) = EXTRACT(YEAR FROM SYSDATE) - 1;

  SELECT MAX(nro_cuota)
  INTO v_num_ultima_cuota
  FROM CUOTA_CREDITO_CLIENTE
  WHERE nro_solic_credito = :b_solic_credito;

  SELECT fecha_venc_cuota, valor_cuota
  INTO v_fecha_venc_ultima, v_valor_ultima_cuota
  FROM CUOTA_CREDITO_CLIENTE
  WHERE nro_solic_credito = :b_solic_credito
    AND nro_cuota = v_num_ultima_cuota;

  IF v_cant_creditos_ano > 1 THEN
      UPDATE CUOTA_CREDITO_CLIENTE
      SET fecha_pago_cuota = fecha_venc_cuota,
          monto_pagado = valor_cuota,
          saldo_por_pagar = 0
      WHERE nro_solic_credito = :b_solic_credito
        AND nro_cuota = v_num_ultima_cuota;
  END IF;

  IF v_tipo_credito = 'Credito de Consumo' THEN
      v_tasa_interes := 0.01;
  ELSIF v_tipo_credito = 'Credito Hipotecario' THEN
      v_tasa_interes := CASE WHEN :b_cant_postergar = 1 THEN 0 ELSE 0.005 END;
  ELSE
      v_tasa_interes := 0.02;
  END IF;

  FOR i IN 1 .. :b_cant_postergar LOOP
      v_nuevo_valor_cuota := ROUND(v_valor_ultima_cuota * (1 + v_tasa_interes));

      INSERT INTO CUOTA_CREDITO_CLIENTE
      (nro_solic_credito, nro_cuota, fecha_venc_cuota, valor_cuota, saldo_por_pagar)
      VALUES
      (:b_solic_credito,
       v_num_ultima_cuota + i,
       ADD_MONTHS(v_fecha_venc_ultima, i),
       v_nuevo_valor_cuota,
       v_nuevo_valor_cuota);
  END LOOP;

  COMMIT;
  DBMS_OUTPUT.PUT_LINE('CASO 2 OK - Cuotas generadas correctamente');

EXCEPTION
  WHEN NO_DATA_FOUND THEN
      DBMS_OUTPUT.PUT_LINE('Error: Datos no encontrados');
  WHEN OTHERS THEN
      DBMS_OUTPUT.PUT_LINE('Error general: ' || SQLERRM);
END;
/