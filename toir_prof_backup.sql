--
-- PostgreSQL database dump
--

\restrict uJkAJ7so1lU1TFExM3Pr2TUc88TeHddYMVH8kz6NFIbZz0YyN6OJyH0bSwh77wB

-- Dumped from database version 18.6
-- Dumped by pg_dump version 18.6

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: toir_prof; Type: DATABASE; Schema: -; Owner: postgres
--

CREATE DATABASE toir_prof WITH TEMPLATE = template0 ENCODING = 'UTF8' LOCALE_PROVIDER = libc LOCALE = 'Russian_Russia.1251';


ALTER DATABASE toir_prof OWNER TO postgres;

\unrestrict uJkAJ7so1lU1TFExM3Pr2TUc88TeHddYMVH8kz6NFIbZz0YyN6OJyH0bSwh77wB
\connect toir_prof
\restrict uJkAJ7so1lU1TFExM3Pr2TUc88TeHddYMVH8kz6NFIbZz0YyN6OJyH0bSwh77wB

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: fn_audit_row(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_audit_row() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_old       jsonb;
    v_new       jsonb;
    v_action    text;
    v_entity_id text;
    v_user      uuid;
    v_ip        inet;
BEGIN
    v_user := fn_current_user_id();
    v_ip := fn_guc_inet('app.client_ip');

    IF TG_OP = 'INSERT' THEN
        v_new := to_jsonb(NEW);
        v_action := 'создание';
        v_entity_id := NEW.id::text;
    ELSIF TG_OP = 'UPDATE' THEN
        v_old := to_jsonb(OLD);
        v_new := to_jsonb(NEW);
        IF (v_old ->> 'status') IS DISTINCT FROM (v_new ->> 'status') THEN
            v_action := 'изменение статуса';
        ELSE
            v_action := 'обновление';
        END IF;
        v_entity_id := NEW.id::text;
    ELSE
        v_old := to_jsonb(OLD);
        v_action := 'удаление';
        v_entity_id := OLD.id::text;
    END IF;

    IF TG_TABLE_NAME = 'users' THEN
        IF v_old IS NOT NULL THEN
            v_old := v_old - 'password_hash';
        END IF;
        IF v_new IS NOT NULL THEN
            v_new := v_new - 'password_hash';
        END IF;
    END IF;

    INSERT INTO audit_log (user_id, entity_type, entity_id, action, old_value, new_value, occurred_at, ip_address)
    VALUES (v_user, TG_ARGV[0], v_entity_id, v_action, v_old, v_new, now(), v_ip);

    RETURN NULL;
END;
$$;


ALTER FUNCTION public.fn_audit_row() OWNER TO postgres;

--
-- Name: fn_brigade_member_role_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_brigade_member_role_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_role text;
BEGIN
    SELECT role INTO v_role FROM users WHERE id = NEW.user_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Пользователь % не найден', NEW.user_id USING ERRCODE = '23503';
    END IF;
    IF v_role <> 'brigade_member' THEN
        RAISE EXCEPTION 'В бригаду можно включить только пользователя с ролью brigade_member (роль пользователя: «%»)', v_role
            USING ERRCODE = 'P0001';
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_brigade_member_role_trg() OWNER TO postgres;

--
-- Name: fn_create_next_schedule_after_order(uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_create_next_schedule_after_order(p_work_order_id uuid) RETURNS uuid
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_wo         work_orders%ROWTYPE;
    v_next_date  date;
    v_new_id     uuid;
    v_created_by uuid;
BEGIN
    SELECT * INTO v_wo FROM work_orders WHERE id = p_work_order_id;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    IF v_wo.maintenance_type_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF v_wo.status NOT IN ('выполнена', 'закрыта') THEN
        RETURN NULL;
    END IF;

    v_next_date := fn_next_maintenance_date(v_wo.equipment_id, v_wo.maintenance_type_id);
    IF v_next_date IS NULL THEN
        RETURN NULL;
    END IF;

    -- Такая дата уже есть в графике — не дублируем.
    IF EXISTS (
        SELECT 1 FROM maintenance_schedule ms
         WHERE ms.equipment_id = v_wo.equipment_id
           AND ms.maintenance_type_id = v_wo.maintenance_type_id
           AND ms.planned_date = v_next_date
    ) THEN
        RETURN NULL;
    END IF;

    v_created_by := COALESCE(fn_current_user_id(), v_wo.created_by);

    INSERT INTO maintenance_schedule (equipment_id, maintenance_type_id, planned_date, status, brigade_id, notes, created_by)
    VALUES (
        v_wo.equipment_id,
        v_wo.maintenance_type_id,
        v_next_date,
        'запланировано',
        v_wo.brigade_id,
        format('Автоматически создана после закрытия заявки %s', v_wo.number),
        v_created_by
    )
    ON CONFLICT (equipment_id, maintenance_type_id, planned_date) DO NOTHING
    RETURNING id INTO v_new_id;

    RETURN v_new_id;
END;
$$;


ALTER FUNCTION public.fn_create_next_schedule_after_order(p_work_order_id uuid) OWNER TO postgres;

--
-- Name: FUNCTION fn_create_next_schedule_after_order(p_work_order_id uuid); Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON FUNCTION public.fn_create_next_schedule_after_order(p_work_order_id uuid) IS 'Создаёт следующую запись графика (статус запланировано) по периодическому виду ТО; возвращает id или NULL';


--
-- Name: fn_current_user_id(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_current_user_id() RETURNS uuid
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    v_id uuid;
BEGIN
    v_id := fn_guc_uuid('app.current_user_id');
    IF v_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM users WHERE id = v_id) THEN
        RETURN NULL;
    END IF;
    RETURN v_id;
END;
$$;


ALTER FUNCTION public.fn_current_user_id() OWNER TO postgres;

--
-- Name: FUNCTION fn_current_user_id(); Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON FUNCTION public.fn_current_user_id() IS 'uuid текущего пользователя из GUC app.current_user_id; NULL, если GUC не задан/некорректен';


--
-- Name: fn_current_user_role(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_current_user_role() RETURNS text
    LANGUAGE sql STABLE
    AS $$
    SELECT NULLIF(btrim(current_setting('app.current_user_role', true)), '');
$$;


ALTER FUNCTION public.fn_current_user_role() OWNER TO postgres;

--
-- Name: FUNCTION fn_current_user_role(); Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON FUNCTION public.fn_current_user_role() IS 'Код роли из GUC app.current_user_role; NULL, если GUC не задан';


--
-- Name: fn_equipment_dates_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_equipment_dates_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.created_at IS NULL THEN
            NEW.created_at := now();
        END IF;
        IF NEW.updated_at IS NULL THEN
            NEW.updated_at := now();
        END IF;
        IF NEW.status = 'выведено из эксплуатации' AND NEW.decommissioned_at IS NULL THEN
            NEW.decommissioned_at := CURRENT_DATE;
        END IF;
    ELSE
        IF NEW.updated_at IS NOT DISTINCT FROM OLD.updated_at THEN
            NEW.updated_at := now();
        END IF;
        IF NEW.status = 'выведено из эксплуатации' AND NEW.decommissioned_at IS NULL THEN
            NEW.decommissioned_at := CURRENT_DATE;
        END IF;
    END IF;

    IF NEW.put_into_operation_at > CURRENT_DATE THEN
        RAISE EXCEPTION 'Дата начала эксплуатации (%) не может быть позже текущей даты', NEW.put_into_operation_at
            USING ERRCODE = 'P0001';
    END IF;
    IF NEW.commissioned_at > NEW.put_into_operation_at THEN
        RAISE EXCEPTION 'Дата ввода в эксплуатацию (%) не может быть позже даты начала эксплуатации (%)',
            NEW.commissioned_at, NEW.put_into_operation_at
            USING ERRCODE = 'P0001';
    END IF;
    IF NEW.decommissioned_at IS NOT NULL AND NEW.decommissioned_at > CURRENT_DATE THEN
        RAISE EXCEPTION 'Дата вывода из эксплуатации (%) не может быть в будущем', NEW.decommissioned_at
            USING ERRCODE = 'P0001';
    END IF;
    IF NEW.decommissioned_at IS NOT NULL AND NEW.decommissioned_at <= NEW.commissioned_at THEN
        RAISE EXCEPTION 'Дата вывода из эксплуатации (%) должна быть позже даты ввода в эксплуатацию (%)',
            NEW.decommissioned_at, NEW.commissioned_at
            USING ERRCODE = 'P0001';
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_equipment_dates_trg() OWNER TO postgres;

--
-- Name: fn_equipment_downtime(uuid, timestamp with time zone, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_equipment_downtime(p_equipment_id uuid, p_from timestamp with time zone, p_to timestamp with time zone) RETURNS numeric
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    v_hours numeric;
BEGIN
    IF p_equipment_id IS NULL OR p_from IS NULL OR p_to IS NULL OR p_to <= p_from THEN
        RETURN 0;
    END IF;

    SELECT ROUND(COALESCE(SUM(
               EXTRACT(EPOCH FROM (
                   LEAST(COALESCE(wo.actual_end_at, now()), p_to)
                   - GREATEST(wo.actual_start_at, p_from)
               )) / 3600.0
           ), 0)::numeric, 2)
      INTO v_hours
      FROM work_orders wo
     WHERE wo.equipment_id = p_equipment_id
       AND wo.actual_start_at IS NOT NULL
       AND wo.status IN ('в работе', 'ожидает материалов', 'выполнена', 'закрыта')
       AND wo.actual_start_at < p_to
       AND COALESCE(wo.actual_end_at, now()) > p_from
       -- непустое пересечение [actual_start, actual_end) с [p_from, p_to)
       AND LEAST(COALESCE(wo.actual_end_at, now()), p_to) > GREATEST(wo.actual_start_at, p_from);

    RETURN COALESCE(v_hours, 0);
END;
$$;


ALTER FUNCTION public.fn_equipment_downtime(p_equipment_id uuid, p_from timestamp with time zone, p_to timestamp with time zone) OWNER TO postgres;

--
-- Name: FUNCTION fn_equipment_downtime(p_equipment_id uuid, p_from timestamp with time zone, p_to timestamp with time zone); Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON FUNCTION public.fn_equipment_downtime(p_equipment_id uuid, p_from timestamp with time zone, p_to timestamp with time zone) IS 'Суммарный простой оборудования (часы, 2 знака) за [p_from, p_to) по фактическим работам; 0 при отсутствии данных';


--
-- Name: fn_equipment_status_guard_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_equipment_status_guard_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF OLD.status = 'выведено из эксплуатации' AND NEW.status IS DISTINCT FROM OLD.status THEN
        RAISE EXCEPTION 'Оборудование выведено из эксплуатации: смена статуса на «%» запрещена (требуется административное вмешательство)', NEW.status
            USING ERRCODE = 'P0001';
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_equipment_status_guard_trg() OWNER TO postgres;

--
-- Name: fn_equipment_status_history_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_equipment_status_history_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_user    uuid;
    v_work_order uuid;
    v_reason  text;
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.status IS NOT DISTINCT FROM OLD.status THEN
        RETURN NULL;
    END IF;

    v_user := fn_current_user_id();

    v_work_order := fn_guc_uuid('app.last_equipment_work_order_id');
    IF v_work_order IS NOT NULL AND NOT EXISTS (SELECT 1 FROM work_orders WHERE id = v_work_order) THEN
        v_work_order := NULL;
    END IF;

    v_reason := NULLIF(btrim(COALESCE(current_setting('app.last_equipment_reason', true), '')), '');

    INSERT INTO equipment_status_history (equipment_id, old_status, new_status, changed_at, changed_by, work_order_id, reason)
    VALUES (
        NEW.id,
        CASE WHEN TG_OP = 'UPDATE' THEN OLD.status ELSE NULL END,
        NEW.status,
        now(),
        v_user,
        v_work_order,
        v_reason
    );
    RETURN NULL;
END;
$$;


ALTER FUNCTION public.fn_equipment_status_history_trg() OWNER TO postgres;

--
-- Name: fn_guc_inet(text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_guc_inet(p_name text) RETURNS inet
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    v_text text;
BEGIN
    v_text := NULLIF(btrim(current_setting(p_name, true)), '');
    IF v_text IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN v_text::inet;
EXCEPTION
    WHEN invalid_text_representation THEN
        RETURN NULL;
END;
$$;


ALTER FUNCTION public.fn_guc_inet(p_name text) OWNER TO postgres;

--
-- Name: FUNCTION fn_guc_inet(p_name text); Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON FUNCTION public.fn_guc_inet(p_name text) IS 'Безопасное чтение inet из GUC (NULL при отсутствии/некорректном значении)';


--
-- Name: fn_guc_uuid(text); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_guc_uuid(p_name text) RETURNS uuid
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    v_text text;
BEGIN
    v_text := NULLIF(btrim(current_setting(p_name, true)), '');
    IF v_text IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN v_text::uuid;
EXCEPTION
    WHEN invalid_text_representation THEN
        RETURN NULL;
END;
$$;


ALTER FUNCTION public.fn_guc_uuid(p_name text) OWNER TO postgres;

--
-- Name: FUNCTION fn_guc_uuid(p_name text); Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON FUNCTION public.fn_guc_uuid(p_name text) IS 'Безопасное чтение uuid из GUC (NULL при отсутствии/некорректном значении)';


--
-- Name: fn_maintenance_schedule_delete_guard_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_maintenance_schedule_delete_guard_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM work_orders WHERE schedule_id = OLD.id) THEN
        RAISE EXCEPTION 'Нельзя удалить запись графика: по ней создана заявка' USING ERRCODE = 'P0001';
    END IF;
    RETURN OLD;
END;
$$;


ALTER FUNCTION public.fn_maintenance_schedule_delete_guard_trg() OWNER TO postgres;

--
-- Name: fn_maintenance_types_deactivate_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_maintenance_types_deactivate_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF OLD.is_active AND NOT NEW.is_active THEN
        IF EXISTS (
            SELECT 1 FROM maintenance_schedule ms
             WHERE ms.maintenance_type_id = NEW.id
               AND ms.status IN ('запланировано', 'назначено', 'выполняется', 'просрочено')
        ) THEN
            RAISE EXCEPTION 'Нельзя деактивировать вид ТО «%»: есть активные записи графика (запланировано/назначено/выполняется/просрочено)', OLD.code
                USING ERRCODE = 'P0001';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_maintenance_types_deactivate_trg() OWNER TO postgres;

--
-- Name: fn_next_maintenance_date(uuid, uuid); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_next_maintenance_date(p_equipment_id uuid, p_maintenance_type_id uuid) RETURNS date
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    v_unit         text;
    v_value        integer;
    v_code         text;
    v_last_date    date;
    v_commissioned date;
BEGIN
    IF p_equipment_id IS NULL OR p_maintenance_type_id IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT mt.periodicity_unit, mt.periodicity_value, mt.code
      INTO v_unit, v_value, v_code
      FROM maintenance_types mt
     WHERE mt.id = p_maintenance_type_id;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    -- Непериодические виды (TP/KR): periodicity_* IS NULL.
    IF v_unit IS NULL OR v_value IS NULL THEN
        RETURN NULL;
    END IF;

    -- Учёт наработки в моточасах в предметной области не задан.
    IF v_unit = 'моточасы' THEN
        RAISE NOTICE 'Вид ТО «%» имеет периодичность в моточасах: расчёт даты следующего ТО не поддерживается (учёт наработки не ведётся)', v_code;
        RETURN NULL;
    END IF;

    IF v_unit <> 'дни' THEN
        RETURN NULL;
    END IF;

    -- Последнее выполненное/закрытое ТО этого вида по оборудованию.
    SELECT MAX(COALESCE(wo.actual_end_at, wo.actual_start_at)::date)
      INTO v_last_date
      FROM work_orders wo
     WHERE wo.equipment_id = p_equipment_id
       AND wo.maintenance_type_id = p_maintenance_type_id
       AND wo.status IN ('выполнена', 'закрыта')
       AND COALESCE(wo.actual_end_at, wo.actual_start_at) IS NOT NULL;

    IF v_last_date IS NULL THEN
        SELECT e.commissioned_at INTO v_commissioned FROM equipment e WHERE e.id = p_equipment_id;
        IF v_commissioned IS NULL THEN
            RETURN NULL;
        END IF;
        v_last_date := v_commissioned;
    END IF;

    RETURN v_last_date + v_value;
END;
$$;


ALTER FUNCTION public.fn_next_maintenance_date(p_equipment_id uuid, p_maintenance_type_id uuid) OWNER TO postgres;

--
-- Name: FUNCTION fn_next_maintenance_date(p_equipment_id uuid, p_maintenance_type_id uuid); Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON FUNCTION public.fn_next_maintenance_date(p_equipment_id uuid, p_maintenance_type_id uuid) IS 'Дата следующего ТО (дни): последнее выполненное/закрытое ТО + период, иначе commissioned_at + период; TP/KR/моточасы → NULL';


--
-- Name: fn_refresh_overdue_schedules(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_refresh_overdue_schedules() RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_count integer;
BEGIN
    UPDATE maintenance_schedule
       SET status = 'просрочено'
     WHERE planned_date < CURRENT_DATE
       AND status IN ('запланировано', 'назначено');
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;


ALTER FUNCTION public.fn_refresh_overdue_schedules() OWNER TO postgres;

--
-- Name: FUNCTION fn_refresh_overdue_schedules(); Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON FUNCTION public.fn_refresh_overdue_schedules() IS 'Помечает просроченные записи графика (planned_date < CURRENT_DATE, статус запланировано/назначено); возвращает число обновлённых';


--
-- Name: fn_touch_updated_at(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_touch_updated_at() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NEW.updated_at IS NOT DISTINCT FROM OLD.updated_at THEN
        NEW.updated_at := now();
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_touch_updated_at() OWNER TO postgres;

--
-- Name: FUNCTION fn_touch_updated_at(); Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON FUNCTION public.fn_touch_updated_at() IS 'BEFORE UPDATE: устанавливает updated_at=now(), если значение не изменено явно';


--
-- Name: fn_users_no_delete_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_users_no_delete_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    RAISE EXCEPTION 'Физическое удаление пользователей запрещено: используйте деактивацию (is_active = false)'
        USING ERRCODE = 'P0001';
END;
$$;


ALTER FUNCTION public.fn_users_no_delete_trg() OWNER TO postgres;

--
-- Name: fn_work_order_materials_delete_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_work_order_materials_delete_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    UPDATE materials
       SET stock_quantity = stock_quantity + OLD.quantity
     WHERE id = OLD.material_id;
    RETURN OLD;
END;
$$;


ALTER FUNCTION public.fn_work_order_materials_delete_trg() OWNER TO postgres;

--
-- Name: fn_work_order_materials_insert_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_work_order_materials_insert_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_role       text;
    v_wo_status  text;
    v_mat        materials%ROWTYPE;
BEGIN
    v_role := fn_current_user_role();

    -- Инженер по ТОиР не имеет права списывать материалы (ERRCODE 42501).
    IF v_role = 'engineer' THEN
        RAISE EXCEPTION 'Инженер по ТОиР не имеет права списывать материалы (роль engineer запрещена)'
            USING ERRCODE = '42501';
    END IF;

    IF NEW.quantity IS NULL OR NEW.quantity <= 0 THEN
        RAISE EXCEPTION 'Количество списываемого материала должно быть больше нуля' USING ERRCODE = 'P0001';
    END IF;

    SELECT status INTO v_wo_status FROM work_orders WHERE id = NEW.work_order_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заявка % не найдена', NEW.work_order_id USING ERRCODE = '23503';
    END IF;
    IF v_wo_status IN ('закрыта', 'отменена') THEN
        RAISE EXCEPTION 'Нельзя списать материалы по заявке в статусе «%»: заявка закрыта или отменена', v_wo_status
            USING ERRCODE = 'P0001';
    END IF;

    -- Блокируем строку материала на время транзакции (защита от гонки по остатку).
    SELECT * INTO v_mat FROM materials WHERE id = NEW.material_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Материал % не найден', NEW.material_id USING ERRCODE = '23503';
    END IF;

    -- Цена: переданная или из справочника на момент списания.
    IF NEW.unit_price IS NULL THEN
        NEW.unit_price := v_mat.price;
    END IF;

    IF v_mat.stock_quantity < NEW.quantity THEN
        RAISE EXCEPTION 'Недостаточно материала «%» (%) на складе: остаток %, требуется %',
            v_mat.name, v_mat.code, v_mat.stock_quantity, NEW.quantity
            USING ERRCODE = 'P0001';
    END IF;

    UPDATE materials
       SET stock_quantity = stock_quantity - NEW.quantity
     WHERE id = v_mat.id;

    IF NEW.written_off_by IS NULL THEN
        NEW.written_off_by := fn_current_user_id();
    END IF;
    IF NEW.written_off_at IS NULL THEN
        NEW.written_off_at := now();
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_work_order_materials_insert_trg() OWNER TO postgres;

--
-- Name: fn_work_order_materials_no_update_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_work_order_materials_no_update_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    RAISE EXCEPTION 'Изменение строки списания материала запрещено: удалите строку и создайте новую'
        USING ERRCODE = 'P0001';
END;
$$;


ALTER FUNCTION public.fn_work_order_materials_no_update_trg() OWNER TO postgres;

--
-- Name: fn_work_orders_brigade_overlap_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_work_orders_brigade_overlap_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_start    timestamptz;
    v_end      timestamptz;
    v_conflict text;
BEGIN
    IF NEW.brigade_id IS NULL OR NEW.status IN ('закрыта', 'отменена') THEN
        RETURN NEW;
    END IF;

    v_start := COALESCE(NEW.actual_start_at, NEW.planned_start_at);
    IF v_start IS NULL THEN
        RETURN NEW;  -- начало не задано — проверка пропускается (по контракту)
    END IF;
    v_end := COALESCE(NEW.actual_end_at, NEW.planned_end_at, 'infinity'::timestamptz);

    SELECT wo.number
      INTO v_conflict
      FROM work_orders wo
     WHERE wo.brigade_id = NEW.brigade_id
       AND wo.id <> NEW.id
       AND wo.status NOT IN ('закрыта', 'отменена')
       AND COALESCE(wo.actual_start_at, wo.planned_start_at) IS NOT NULL
       AND COALESCE(wo.actual_start_at, wo.planned_start_at) < v_end
       AND COALESCE(wo.actual_end_at, wo.planned_end_at, 'infinity'::timestamptz) > v_start
     ORDER BY COALESCE(wo.actual_start_at, wo.planned_start_at)
     LIMIT 1;

    IF v_conflict IS NOT NULL THEN
        RAISE EXCEPTION 'Бригада уже назначена на пересекающуюся заявку %: периоды работ не должны пересекаться', v_conflict
            USING ERRCODE = '23P01';
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_work_orders_brigade_overlap_trg() OWNER TO postgres;

--
-- Name: fn_work_orders_dates_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_work_orders_dates_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.created_at IS NULL THEN
            NEW.created_at := now();
        END IF;
        IF NEW.updated_at IS NULL THEN
            NEW.updated_at := now();
        END IF;

        -- Если заявку сразу вставляют в статусе «в работе»/«выполнена»/«закрыта»
        -- (обычно запрещено триггером статусов), фактические даты заполняются здесь.
        IF NEW.status IN ('в работе', 'ожидает материалов', 'выполнена', 'закрыта') AND NEW.actual_start_at IS NULL THEN
            NEW.actual_start_at := clock_timestamp();
        END IF;
        IF NEW.status IN ('выполнена', 'закрыта') AND NEW.actual_end_at IS NULL THEN
            NEW.actual_end_at := clock_timestamp();
        END IF;
    ELSE
        IF NEW.created_at IS DISTINCT FROM OLD.created_at THEN
            RAISE EXCEPTION 'Дату создания заявки изменять нельзя' USING ERRCODE = 'P0001';
        END IF;
        IF NEW.updated_at IS NOT DISTINCT FROM OLD.updated_at THEN
            NEW.updated_at := now();
        END IF;

        -- Автоустановка фактического старта при переходе в «в работе».
        IF NEW.status = 'в работе' AND OLD.status IS DISTINCT FROM 'в работе' AND NEW.actual_start_at IS NULL THEN
            NEW.actual_start_at := clock_timestamp();
        END IF;
        -- Автоустановка фактического окончания при переходе в «выполнена».
        IF NEW.status = 'выполнена' AND OLD.status IS DISTINCT FROM 'выполнена' AND NEW.actual_end_at IS NULL THEN
            NEW.actual_end_at := clock_timestamp();
        END IF;

        IF OLD.actual_start_at IS NOT NULL AND NEW.actual_start_at IS NULL THEN
            RAISE EXCEPTION 'Нельзя очистить фактическую дату начала работ' USING ERRCODE = 'P0001';
        END IF;
        IF OLD.actual_end_at IS NOT NULL AND NEW.actual_end_at IS NULL THEN
            RAISE EXCEPTION 'Нельзя очистить фактическую дату окончания работ' USING ERRCODE = 'P0001';
        END IF;
    END IF;

    -- ---- Проверки дат (P0001, чтобы API мог отличить от CHECK 23514) ----
    IF NEW.created_at > now() THEN
        RAISE EXCEPTION 'Дата создания заявки (%) не может быть в будущем', NEW.created_at
            USING ERRCODE = 'P0001';
    END IF;

    IF NEW.planned_start_at IS NOT NULL AND NEW.planned_start_at < NEW.created_at THEN
        RAISE EXCEPTION 'Плановая дата начала (%) не может быть раньше даты создания заявки (%)',
            NEW.planned_start_at, NEW.created_at
            USING ERRCODE = 'P0001';
    END IF;
    IF NEW.planned_start_at IS NOT NULL AND NEW.planned_end_at IS NOT NULL AND NEW.planned_end_at <= NEW.planned_start_at THEN
        RAISE EXCEPTION 'Плановая дата окончания (%) должна быть позже плановой даты начала (%)',
            NEW.planned_end_at, NEW.planned_start_at
            USING ERRCODE = 'P0001';
    END IF;

    IF NEW.actual_end_at IS NOT NULL AND NEW.actual_start_at IS NULL THEN
        RAISE EXCEPTION 'Фактическая дата окончания не может быть указана без фактической даты начала'
            USING ERRCODE = 'P0001';
    END IF;
    IF NEW.actual_start_at IS NOT NULL AND NEW.actual_start_at < NEW.created_at THEN
        RAISE EXCEPTION 'Фактическая дата начала (%) не может быть раньше даты создания заявки (%)',
            NEW.actual_start_at, NEW.created_at
            USING ERRCODE = 'P0001';
    END IF;
    IF NEW.actual_start_at IS NOT NULL AND NEW.actual_end_at IS NOT NULL AND NEW.actual_end_at <= NEW.actual_start_at THEN
        RAISE EXCEPTION 'Фактическая дата окончания (%) должна быть позже фактической даты начала (%)',
            NEW.actual_end_at, NEW.actual_start_at
            USING ERRCODE = 'P0001';
    END IF;

    -- Примечание: фактические даты автоматически заполняются при переходах в «в работе»
    -- и «выполнена»; корректность перехода контролирует trg_work_orders_status (он
    -- срабатывает после этого триггера). Явные попытки очистить или задать некорректные
    -- фактические даты отклоняются выше.
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_work_orders_dates_trg() OWNER TO postgres;

--
-- Name: fn_work_orders_delete_guard_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_work_orders_delete_guard_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF OLD.status <> 'создана' THEN
        RAISE EXCEPTION 'Удалять можно только заявки в статусе «создана» (текущий статус: «%»)', OLD.status
            USING ERRCODE = 'P0001';
    END IF;
    RETURN OLD;
END;
$$;


ALTER FUNCTION public.fn_work_orders_delete_guard_trg() OWNER TO postgres;

--
-- Name: fn_work_orders_equipment_active_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_work_orders_equipment_active_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_status text;
BEGIN
    SELECT status INTO v_status FROM equipment WHERE id = NEW.equipment_id;
    IF v_status = 'выведено из эксплуатации' THEN
        RAISE EXCEPTION 'Оборудование выведено из эксплуатации: создание заявки запрещено'
            USING ERRCODE = 'P0001';
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_work_orders_equipment_active_trg() OWNER TO postgres;

--
-- Name: fn_work_orders_equipment_sync_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_work_orders_equipment_sync_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_user   uuid;
    v_reason text;
BEGIN
    IF NEW.status IS NOT DISTINCT FROM OLD.status THEN
        RETURN NULL;
    END IF;

    v_user := fn_current_user_id();

    IF NEW.status IN ('в работе', 'ожидает материалов') THEN
        v_reason := format('Заявка %s переведена в статус «%s»', NEW.number, NEW.status);
        PERFORM set_config('app.last_equipment_reason', v_reason, true);
        PERFORM set_config('app.last_equipment_work_order_id', NEW.id::text, true);
        UPDATE equipment
           SET status = 'в ремонте',
               updated_by = COALESCE(v_user, updated_by),
               updated_at = now()
         WHERE id = NEW.equipment_id
           AND status = 'в работе';
        PERFORM set_config('app.last_equipment_reason', '', true);
        PERFORM set_config('app.last_equipment_work_order_id', '', true);

    ELSIF NEW.status IN ('закрыта', 'отменена') THEN
        IF EXISTS (SELECT 1 FROM equipment WHERE id = NEW.equipment_id AND status = 'в ремонте')
           AND NOT EXISTS (
                SELECT 1 FROM work_orders wo
                 WHERE wo.equipment_id = NEW.equipment_id
                   AND wo.id <> NEW.id
                   AND wo.status IN ('назначена', 'в работе', 'ожидает материалов', 'выполнена')
           ) THEN
            v_reason := format('Заявка %s переведена в статус «%s»; других активных заявок по оборудованию нет', NEW.number, NEW.status);
            PERFORM set_config('app.last_equipment_reason', v_reason, true);
            PERFORM set_config('app.last_equipment_work_order_id', NEW.id::text, true);
            UPDATE equipment
               SET status = 'в работе',
                   updated_by = COALESCE(v_user, updated_by),
                   updated_at = now()
             WHERE id = NEW.equipment_id
               AND status = 'в ремонте';
            PERFORM set_config('app.last_equipment_reason', '', true);
            PERFORM set_config('app.last_equipment_work_order_id', '', true);
        END IF;
    END IF;

    RETURN NULL;
END;
$$;


ALTER FUNCTION public.fn_work_orders_equipment_sync_trg() OWNER TO postgres;

--
-- Name: fn_work_orders_number_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_work_orders_number_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NEW.number IS NULL OR btrim(NEW.number) = '' THEN
        NEW.number := 'Z-'
            || to_char(COALESCE(NEW.created_at, now()), 'YYYY')
            || '-'
            || lpad(nextval('work_order_number_seq')::text, 4, '0');
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_work_orders_number_trg() OWNER TO postgres;

--
-- Name: fn_work_orders_status_history_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_work_orders_status_history_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_user    uuid;
    v_comment text;
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.status IS NOT DISTINCT FROM OLD.status THEN
        RETURN NULL;
    END IF;

    v_user := fn_current_user_id();
    v_comment := NULLIF(btrim(COALESCE(current_setting('app.last_status_comment', true), '')), '');

    INSERT INTO work_order_status_history (work_order_id, old_status, new_status, changed_at, changed_by, comment)
    VALUES (
        NEW.id,
        CASE WHEN TG_OP = 'UPDATE' THEN OLD.status ELSE NULL END,
        NEW.status,
        now(),
        v_user,
        v_comment
    );
    RETURN NULL;
END;
$$;


ALTER FUNCTION public.fn_work_orders_status_history_trg() OWNER TO postgres;

--
-- Name: fn_work_orders_status_trg(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_work_orders_status_trg() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_role text := fn_current_user_role();
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status NOT IN ('создана', 'назначена') THEN
            RAISE EXCEPTION 'Недопустимый статус заявки при создании: «%». При создании допустимы «создана» и «назначена»', NEW.status
                USING ERRCODE = 'P0001';
        END IF;
        IF NEW.status = 'назначена' THEN
            IF NEW.brigade_id IS NULL THEN
                RAISE EXCEPTION 'Для статуса «назначена» обязательна бригада (brigade_id)' USING ERRCODE = 'P0001';
            END IF;
            IF v_role = 'master' AND NEW.master_id IS NULL THEN
                RAISE EXCEPTION 'Мастер цеха при назначении заявки должен указать master_id' USING ERRCODE = 'P0001';
            END IF;
        END IF;
        RETURN NEW;
    END IF;

    -- UPDATE: проверки только при фактической смене статуса
    -- (переназначение бригады и изменение нестатусных полей разрешены без перехода).
    IF NEW.status IS DISTINCT FROM OLD.status THEN
        IF OLD.status IN ('закрыта', 'отменена') THEN
            RAISE EXCEPTION 'Заявка в терминальном статусе «%»: изменение статуса запрещено', OLD.status
                USING ERRCODE = 'P0001';
        END IF;

        -- Отмена допустима из любого нетерминального статуса, кроме «выполнена»
        -- (после старта — только admin, см. проверку ниже). Это соответствует §4.3.6
        -- (правило отмены после старта), §5.3 (cancel) и демо-сценарию 4.
        IF NOT (
               (OLD.status = 'создана'            AND NEW.status IN ('назначена', 'отменена'))
            OR (OLD.status = 'назначена'          AND NEW.status IN ('в работе', 'отменена'))
            OR (OLD.status = 'в работе'           AND NEW.status IN ('ожидает материалов', 'выполнена', 'отменена'))
            OR (OLD.status = 'ожидает материалов' AND NEW.status IN ('в работе', 'выполнена', 'отменена'))
            OR (OLD.status = 'выполнена'          AND NEW.status = 'закрыта')
        ) THEN
            RAISE EXCEPTION 'Недопустимый переход статуса заявки: «%» → «%»', OLD.status, NEW.status
                USING ERRCODE = 'P0001';
        END IF;

        -- Отмена: после фактического старта — только администратор.
        IF NEW.status = 'отменена' THEN
            IF COALESCE(OLD.actual_start_at, NEW.actual_start_at) IS NOT NULL
               OR OLD.status IN ('в работе', 'ожидает материалов') THEN
                IF COALESCE(v_role, '') <> 'admin' THEN
                    RAISE EXCEPTION 'Отмена заявки после начала работ разрешена только администратору (текущая роль: «%»)', COALESCE(v_role, 'не задана')
                        USING ERRCODE = 'P0001';
                END IF;
            END IF;
        END IF;

        -- Назначение: бригада обязательна; мастер обязан указать master_id.
        IF NEW.status = 'назначена' THEN
            IF NEW.brigade_id IS NULL THEN
                RAISE EXCEPTION 'Для статуса «назначена» обязательна бригада (brigade_id)' USING ERRCODE = 'P0001';
            END IF;
            IF v_role = 'master' AND NEW.master_id IS NULL THEN
                RAISE EXCEPTION 'Мастер цеха при назначении заявки должен указать master_id' USING ERRCODE = 'P0001';
            END IF;
        END IF;
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_work_orders_status_trg() OWNER TO postgres;

--
-- Name: fn_workshop_report(uuid, timestamp with time zone, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_workshop_report(p_workshop_id uuid, p_from timestamp with time zone, p_to timestamp with time zone) RETURNS TABLE(section text, metric text, dimension text, value numeric, unit text)
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    v_from timestamptz := COALESCE(p_from, '-infinity'::timestamptz);
    v_to   timestamptz := COALESCE(p_to, now());
BEGIN
    RETURN QUERY
    SELECT b.section, b.metric, b.dimension, b.value, b.unit
      FROM (
        -- Оборудование цеха: всего
        SELECT 'equipment'::text AS section, 'total'::text AS metric, NULL::text AS dimension,
               COUNT(*)::numeric AS value, 'ед.'::text AS unit
          FROM equipment e
         WHERE e.workshop_id = p_workshop_id

        UNION ALL
        -- Оборудование цеха: по статусам
        SELECT 'equipment'::text, 'by_status'::text, e.status::text,
               COUNT(*)::numeric, 'ед.'::text
          FROM equipment e
         WHERE e.workshop_id = p_workshop_id
         GROUP BY e.status

        UNION ALL
        -- Заявки: создано за период
        SELECT 'work_orders'::text, 'created'::text, NULL::text,
               COUNT(*)::numeric, 'заявок'::text
          FROM work_orders wo
          JOIN equipment e ON e.id = wo.equipment_id
         WHERE e.workshop_id = p_workshop_id
           AND wo.created_at >= v_from AND wo.created_at < v_to

        UNION ALL
        -- Заявки: выполнено/закрыто за период (по фактическому окончанию)
        SELECT 'work_orders'::text, 'completed'::text, NULL::text,
               COUNT(*)::numeric, 'заявок'::text
          FROM work_orders wo
          JOIN equipment e ON e.id = wo.equipment_id
         WHERE e.workshop_id = p_workshop_id
           AND wo.status IN ('выполнена', 'закрыта')
           AND wo.actual_end_at IS NOT NULL
           AND wo.actual_end_at >= v_from AND wo.actual_end_at < v_to

        UNION ALL
        -- Заявки: просроченные на конец периода
        SELECT 'work_orders'::text, 'overdue'::text, NULL::text,
               COUNT(*)::numeric, 'заявок'::text
          FROM work_orders wo
          JOIN equipment e ON e.id = wo.equipment_id
         WHERE e.workshop_id = p_workshop_id
           AND wo.planned_end_at IS NOT NULL
           AND wo.planned_end_at < v_to
           AND wo.status NOT IN ('закрыта', 'отменена')

        UNION ALL
        -- Заявки: средняя длительность фактических работ (часы)
        SELECT 'work_orders'::text, 'avg_completion_hours'::text, NULL::text,
               ROUND(AVG(EXTRACT(EPOCH FROM (wo.actual_end_at - wo.actual_start_at)) / 3600.0)::numeric, 2),
               'ч'::text
          FROM work_orders wo
          JOIN equipment e ON e.id = wo.equipment_id
         WHERE e.workshop_id = p_workshop_id
           AND wo.status IN ('выполнена', 'закрыта')
           AND wo.actual_start_at IS NOT NULL
           AND wo.actual_end_at IS NOT NULL
           AND wo.actual_end_at >= v_from AND wo.actual_end_at < v_to

        UNION ALL
        -- Простои: сумма по оборудованию цеха
        SELECT 'downtime'::text, 'total_hours'::text, NULL::text,
               ROUND(COALESCE(SUM(fn_equipment_downtime(e.id, v_from, v_to)), 0)::numeric, 2),
               'ч'::text
          FROM equipment e
         WHERE e.workshop_id = p_workshop_id

        UNION ALL
        -- Причины отказов: топ-5 причин аварийных заявок за период
        SELECT 'failure_reasons'::text, 'top'::text, fr.reason::text,
               fr.cnt::numeric, 'заявок'::text
          FROM (
            SELECT wo.reason, COUNT(*) AS cnt
              FROM work_orders wo
              JOIN equipment e ON e.id = wo.equipment_id
             WHERE e.workshop_id = p_workshop_id
               AND wo.order_type = 'аварийная'
               AND wo.reason IS NOT NULL
               AND wo.created_at >= v_from AND wo.created_at < v_to
             GROUP BY wo.reason
             ORDER BY COUNT(*) DESC, wo.reason
             LIMIT 5
          ) fr

        UNION ALL
        -- Расход материалов: топ-5 по количеству за период
        SELECT 'materials'::text, 'top'::text, mt.name::text,
               mt.qty::numeric, mt.unit::text
          FROM (
            SELECT m.name, m.unit, SUM(wom.quantity) AS qty
              FROM work_order_materials wom
              JOIN work_orders wo ON wo.id = wom.work_order_id
              JOIN equipment e ON e.id = wo.equipment_id
              JOIN materials m ON m.id = wom.material_id
             WHERE e.workshop_id = p_workshop_id
               AND wom.written_off_at >= v_from AND wom.written_off_at < v_to
             GROUP BY m.name, m.unit
             ORDER BY SUM(wom.quantity) DESC, m.name
             LIMIT 5
          ) mt
      ) b
     ORDER BY
        CASE b.section
            WHEN 'equipment'       THEN 1
            WHEN 'work_orders'     THEN 2
            WHEN 'downtime'        THEN 3
            WHEN 'failure_reasons' THEN 4
            WHEN 'materials'       THEN 5
            ELSE 9
        END,
        CASE b.metric
            WHEN 'total'                THEN 1
            WHEN 'by_status'            THEN 2
            WHEN 'created'              THEN 1
            WHEN 'completed'            THEN 2
            WHEN 'overdue'              THEN 3
            WHEN 'avg_completion_hours' THEN 4
            WHEN 'total_hours'          THEN 1
            WHEN 'top'                  THEN 1
            ELSE 9
        END,
        b.value DESC NULLS LAST,
        b.dimension NULLS LAST;
END;
$$;


ALTER FUNCTION public.fn_workshop_report(p_workshop_id uuid, p_from timestamp with time zone, p_to timestamp with time zone) OWNER TO postgres;

--
-- Name: FUNCTION fn_workshop_report(p_workshop_id uuid, p_from timestamp with time zone, p_to timestamp with time zone); Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON FUNCTION public.fn_workshop_report(p_workshop_id uuid, p_from timestamp with time zone, p_to timestamp with time zone) IS 'Сводка по цеху за период для отчётов/аналитики API (строки section/metric/dimension/value/unit)';


--
-- Name: sp_workshop_report(uuid, timestamp with time zone, timestamp with time zone, refcursor); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.sp_workshop_report(IN p_workshop_id uuid, IN p_from timestamp with time zone, IN p_to timestamp with time zone, INOUT p_cursor refcursor)
    LANGUAGE plpgsql
    AS $$
BEGIN
    OPEN p_cursor FOR
        SELECT section, metric, dimension, value, unit
          FROM fn_workshop_report(p_workshop_id, p_from, p_to);
END;
$$;


ALTER PROCEDURE public.sp_workshop_report(IN p_workshop_id uuid, IN p_from timestamp with time zone, IN p_to timestamp with time zone, INOUT p_cursor refcursor) OWNER TO postgres;

--
-- Name: PROCEDURE sp_workshop_report(IN p_workshop_id uuid, IN p_from timestamp with time zone, IN p_to timestamp with time zone, INOUT p_cursor refcursor); Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON PROCEDURE public.sp_workshop_report(IN p_workshop_id uuid, IN p_from timestamp with time zone, IN p_to timestamp with time zone, INOUT p_cursor refcursor) IS 'Хранимая процедура: открывает курсор на результат fn_workshop_report';


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: audit_log; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.audit_log (
    id bigint NOT NULL,
    user_id uuid,
    entity_type text NOT NULL,
    entity_id text,
    action text NOT NULL,
    old_value jsonb,
    new_value jsonb,
    occurred_at timestamp with time zone DEFAULT now() NOT NULL,
    ip_address inet,
    CONSTRAINT chk_audit_action CHECK ((action = ANY (ARRAY['создание'::text, 'обновление'::text, 'удаление'::text, 'изменение статуса'::text])))
);


ALTER TABLE public.audit_log OWNER TO postgres;

--
-- Name: TABLE audit_log; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.audit_log IS 'Журнал аудита изменений; заполняется триггерами trg_audit_*; пользователь — из GUC app.current_user_id';


--
-- Name: COLUMN audit_log.entity_type; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.audit_log.entity_type IS 'equipment | work_order | work_order_material | maintenance_schedule | maintenance_type | material | user | brigade';


--
-- Name: COLUMN audit_log.entity_id; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.audit_log.entity_id IS 'Идентификатор сущности (uuid в текстовом виде)';


--
-- Name: audit_log_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.audit_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.audit_log_id_seq OWNER TO postgres;

--
-- Name: audit_log_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.audit_log_id_seq OWNED BY public.audit_log.id;


--
-- Name: brigade_members; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.brigade_members (
    brigade_id uuid NOT NULL,
    user_id uuid NOT NULL,
    is_foreman boolean DEFAULT false NOT NULL,
    joined_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE public.brigade_members OWNER TO postgres;

--
-- Name: TABLE brigade_members; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.brigade_members IS 'Состав бригад; пользователь может состоять только в одной бригаде';


--
-- Name: COLUMN brigade_members.is_foreman; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.brigade_members.is_foreman IS 'Признак бригадира (по контракту — один бригадир на бригаду, контролируется API)';


--
-- Name: brigades; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.brigades (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code character varying(20) NOT NULL,
    name text NOT NULL,
    specialization text,
    workshop_id uuid,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_brigades_code_not_blank CHECK ((btrim((code)::text) <> ''::text)),
    CONSTRAINT chk_brigades_name_not_blank CHECK ((btrim(name) <> ''::text))
);


ALTER TABLE public.brigades OWNER TO postgres;

--
-- Name: TABLE brigades; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.brigades IS 'Ремонтные бригады; workshop_id IS NULL — мобильная бригада';


--
-- Name: equipment; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.equipment (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    inventory_number character varying(50) NOT NULL,
    name text NOT NULL,
    model text,
    serial_number text,
    manufacturer text,
    warranty_until date,
    passport_url text,
    workshop_id uuid NOT NULL,
    status text DEFAULT 'в работе'::text NOT NULL,
    commissioned_at date NOT NULL,
    put_into_operation_at date NOT NULL,
    decommissioned_at date,
    created_by uuid,
    updated_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_equipment_dates CHECK ((commissioned_at <= put_into_operation_at)),
    CONSTRAINT chk_equipment_decommissioned_after_commissioned CHECK (((decommissioned_at IS NULL) OR (decommissioned_at > commissioned_at))),
    CONSTRAINT chk_equipment_decommissioned_required CHECK (((status <> 'выведено из эксплуатации'::text) OR (decommissioned_at IS NOT NULL))),
    CONSTRAINT chk_equipment_inventory_not_blank CHECK ((btrim((inventory_number)::text) <> ''::text)),
    CONSTRAINT chk_equipment_name_not_blank CHECK ((btrim(name) <> ''::text)),
    CONSTRAINT chk_equipment_status CHECK ((status = ANY (ARRAY['в работе'::text, 'в ремонте'::text, 'в простое'::text, 'выведено из эксплуатации'::text])))
);


ALTER TABLE public.equipment OWNER TO postgres;

--
-- Name: TABLE equipment; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.equipment IS 'Единицы оборудования; удаление запрещено при наличии заявок/графика (RESTRICT)';


--
-- Name: COLUMN equipment.status; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.equipment.status IS 'в работе | в ремонте | в простое | выведено из эксплуатации';


--
-- Name: COLUMN equipment.commissioned_at; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.equipment.commissioned_at IS 'Дата ввода в эксплуатацию (commissioned)';


--
-- Name: COLUMN equipment.put_into_operation_at; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.equipment.put_into_operation_at IS 'Дата начала эксплуатации; не позже CURRENT_DATE';


--
-- Name: equipment_status_history; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.equipment_status_history (
    id bigint NOT NULL,
    equipment_id uuid NOT NULL,
    old_status text,
    new_status text NOT NULL,
    changed_at timestamp with time zone DEFAULT now() NOT NULL,
    changed_by uuid,
    work_order_id uuid,
    reason text
);


ALTER TABLE public.equipment_status_history OWNER TO postgres;

--
-- Name: TABLE equipment_status_history; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.equipment_status_history IS 'История изменения статусов оборудования; заполняется триггером trg_equipment_status_history';


--
-- Name: equipment_status_history_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.equipment_status_history_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.equipment_status_history_id_seq OWNER TO postgres;

--
-- Name: equipment_status_history_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.equipment_status_history_id_seq OWNED BY public.equipment_status_history.id;


--
-- Name: maintenance_schedule; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.maintenance_schedule (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    equipment_id uuid NOT NULL,
    maintenance_type_id uuid NOT NULL,
    planned_date date NOT NULL,
    status text DEFAULT 'запланировано'::text NOT NULL,
    brigade_id uuid,
    notes text,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    completed_at timestamp with time zone,
    CONSTRAINT chk_schedule_status CHECK ((status = ANY (ARRAY['запланировано'::text, 'назначено'::text, 'выполняется'::text, 'выполнено'::text, 'отменено'::text, 'просрочено'::text])))
);


ALTER TABLE public.maintenance_schedule OWNER TO postgres;

--
-- Name: TABLE maintenance_schedule; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.maintenance_schedule IS 'График плановых ТО; запись графика связана с заявкой отношением 0..1—0..1 (work_orders.schedule_id UNIQUE)';


--
-- Name: COLUMN maintenance_schedule.status; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.maintenance_schedule.status IS 'запланировано | назначено | выполняется | выполнено | отменено | просрочено';


--
-- Name: maintenance_types; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.maintenance_types (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code character varying(20) NOT NULL,
    name text NOT NULL,
    description text,
    periodicity_value integer,
    periodicity_unit text,
    planned_duration_hours numeric(6,2) NOT NULL,
    requires_shutdown boolean DEFAULT false NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_maintenance_types_code_not_blank CHECK ((btrim((code)::text) <> ''::text)),
    CONSTRAINT chk_maintenance_types_duration CHECK ((planned_duration_hours > (0)::numeric)),
    CONSTRAINT chk_maintenance_types_name_not_blank CHECK ((btrim(name) <> ''::text)),
    CONSTRAINT chk_maintenance_types_periodicity_pair CHECK ((((periodicity_value IS NULL) AND (periodicity_unit IS NULL)) OR ((periodicity_value IS NOT NULL) AND (periodicity_value > 0) AND (periodicity_unit IS NOT NULL)))),
    CONSTRAINT chk_maintenance_types_periodicity_unit CHECK (((periodicity_unit IS NULL) OR (periodicity_unit = ANY (ARRAY['дни'::text, 'моточасы'::text])))),
    CONSTRAINT chk_maintenance_types_periodicity_value CHECK (((periodicity_value IS NULL) OR (periodicity_value > 0)))
);


ALTER TABLE public.maintenance_types OWNER TO postgres;

--
-- Name: TABLE maintenance_types; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.maintenance_types IS 'Справочник видов ТОиР (TO-1..TO-4 — периодические, TP/KR — по факту)';


--
-- Name: COLUMN maintenance_types.periodicity_value; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.maintenance_types.periodicity_value IS 'Периодичность (число); NULL вместе с periodicity_unit — непериодический вид (TP/KR)';


--
-- Name: COLUMN maintenance_types.periodicity_unit; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.maintenance_types.periodicity_unit IS 'дни | моточасы; моточасы в расчёте дат не используются (см. DATABASE.md)';


--
-- Name: materials; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.materials (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code character varying(20) NOT NULL,
    name text NOT NULL,
    unit text NOT NULL,
    stock_quantity numeric(12,3) DEFAULT 0 NOT NULL,
    min_stock numeric(12,3) DEFAULT 0 NOT NULL,
    storage_location text,
    price numeric(12,2) DEFAULT 0 NOT NULL,
    supplier text,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_materials_code_not_blank CHECK ((btrim((code)::text) <> ''::text)),
    CONSTRAINT chk_materials_min_stock CHECK ((min_stock >= (0)::numeric)),
    CONSTRAINT chk_materials_name_not_blank CHECK ((btrim(name) <> ''::text)),
    CONSTRAINT chk_materials_price CHECK ((price >= (0)::numeric)),
    CONSTRAINT chk_materials_stock CHECK ((stock_quantity >= (0)::numeric)),
    CONSTRAINT chk_materials_unit CHECK ((unit = ANY (ARRAY['шт'::text, 'кг'::text, 'м'::text, 'л'::text, 'рул'::text])))
);


ALTER TABLE public.materials OWNER TO postgres;

--
-- Name: TABLE materials; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.materials IS 'Складской справочник материалов и запчастей; остаток уменьшается триггером списания по заявке';


--
-- Name: COLUMN materials.code; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.materials.code IS 'Код материала (например, М-001 — кириллическая «М»)';


--
-- Name: refresh_tokens; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.refresh_tokens (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    token_hash text NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    revoked_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_refresh_tokens_hash_not_blank CHECK ((btrim(token_hash) <> ''::text))
);


ALTER TABLE public.refresh_tokens OWNER TO postgres;

--
-- Name: TABLE refresh_tokens; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.refresh_tokens IS 'Refresh-токены (хранится SHA-256 хеш); ротация и отзыв — API';


--
-- Name: report_links; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.report_links (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    token text NOT NULL,
    report_type text NOT NULL,
    params jsonb,
    created_by uuid,
    expires_at timestamp with time zone NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_report_links_token_not_blank CHECK ((btrim(token) <> ''::text))
);


ALTER TABLE public.report_links OWNER TO postgres;

--
-- Name: TABLE report_links; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.report_links IS 'Временные ссылки на отчёты (TTL 15 секунд, контролируется API)';


--
-- Name: COLUMN report_links.report_type; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.report_links.report_type IS 'equipment | work-order | workshop | materials | brigade';


--
-- Name: users; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.users (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    email text NOT NULL,
    phone text NOT NULL,
    last_name text NOT NULL,
    first_name text NOT NULL,
    middle_name text,
    password_hash text NOT NULL,
    role text NOT NULL,
    workshop_id uuid,
    is_active boolean DEFAULT true NOT NULL,
    registered_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_users_email_format CHECK ((email ~ '^[^@ ]+@[^@ ]+[.][^@ ]+$'::text)),
    CONSTRAINT chk_users_email_lowercase CHECK ((email = lower(email))),
    CONSTRAINT chk_users_first_name_not_blank CHECK ((btrim(first_name) <> ''::text)),
    CONSTRAINT chk_users_last_name_not_blank CHECK ((btrim(last_name) <> ''::text)),
    CONSTRAINT chk_users_master_workshop CHECK (((role <> 'master'::text) OR (workshop_id IS NOT NULL))),
    CONSTRAINT chk_users_phone_format CHECK ((phone ~ '^[+]?[0-9][0-9 ()-]{5,19}$'::text)),
    CONSTRAINT chk_users_role CHECK ((role = ANY (ARRAY['admin'::text, 'engineer'::text, 'master'::text, 'brigade_member'::text, 'manager'::text])))
);


ALTER TABLE public.users OWNER TO postgres;

--
-- Name: TABLE users; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.users IS 'Пользователи системы; физическое удаление запрещено (деактивация is_active=false)';


--
-- Name: COLUMN users.email; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.users.email IS 'Уникальный email, только в нижнем регистре';


--
-- Name: COLUMN users.password_hash; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.users.password_hash IS 'PBKDF2$<iterations>$<saltBase64>$<hashBase64> (PBKDF2-HMAC-SHA256)';


--
-- Name: COLUMN users.role; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.users.role IS 'admin | engineer | master | brigade_member | manager';


--
-- Name: COLUMN users.workshop_id; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.users.workshop_id IS 'Цех (обязателен для master); для brigade_member привязка через brigade_members';


--
-- Name: work_order_materials; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.work_order_materials (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    work_order_id uuid NOT NULL,
    material_id uuid NOT NULL,
    quantity numeric(12,3) NOT NULL,
    unit_price numeric(12,2) NOT NULL,
    total numeric(14,2) GENERATED ALWAYS AS (round((quantity * unit_price), 2)) STORED,
    written_off_at timestamp with time zone DEFAULT now() NOT NULL,
    written_off_by uuid,
    CONSTRAINT chk_wom_quantity CHECK ((quantity > (0)::numeric)),
    CONSTRAINT chk_wom_unit_price CHECK ((unit_price >= (0)::numeric))
);


ALTER TABLE public.work_order_materials OWNER TO postgres;

--
-- Name: TABLE work_order_materials; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.work_order_materials IS 'Списанные по заявке материалы; INSERT уменьшает остаток, DELETE возвращает; UPDATE запрещён';


--
-- Name: COLUMN work_order_materials.unit_price; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.work_order_materials.unit_price IS 'Цена на момент списания (из materials.price, если не передана)';


--
-- Name: COLUMN work_order_materials.total; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.work_order_materials.total IS 'Генерируемое поле: round(quantity * unit_price, 2)';


--
-- Name: work_order_number_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.work_order_number_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.work_order_number_seq OWNER TO postgres;

--
-- Name: SEQUENCE work_order_number_seq; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON SEQUENCE public.work_order_number_seq IS 'Сквозной счётчик порядковых номеров заявок для формата Z-<год>-<номер 4+ цифры>';


--
-- Name: work_order_status_history; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.work_order_status_history (
    id bigint NOT NULL,
    work_order_id uuid NOT NULL,
    old_status text,
    new_status text NOT NULL,
    changed_at timestamp with time zone DEFAULT now() NOT NULL,
    changed_by uuid,
    comment text
);


ALTER TABLE public.work_order_status_history OWNER TO postgres;

--
-- Name: TABLE work_order_status_history; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.work_order_status_history IS 'История статусов заявок; заполняется триггером trg_work_orders_status_history, comment — из GUC app.last_status_comment';


--
-- Name: work_order_status_history_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.work_order_status_history_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.work_order_status_history_id_seq OWNER TO postgres;

--
-- Name: work_order_status_history_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.work_order_status_history_id_seq OWNED BY public.work_order_status_history.id;


--
-- Name: work_orders; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.work_orders (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    number character varying(32) NOT NULL,
    order_type text NOT NULL,
    priority text DEFAULT 'средний'::text NOT NULL,
    status text DEFAULT 'создана'::text NOT NULL,
    equipment_id uuid NOT NULL,
    maintenance_type_id uuid,
    schedule_id uuid,
    description text NOT NULL,
    reason text,
    created_by uuid NOT NULL,
    master_id uuid,
    brigade_id uuid,
    planned_start_at timestamp with time zone,
    planned_end_at timestamp with time zone,
    actual_start_at timestamp with time zone,
    actual_end_at timestamp with time zone,
    report text,
    cancellation_reason text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_work_orders_actual_period CHECK (((actual_start_at IS NULL) OR (actual_end_at IS NULL) OR (actual_end_at > actual_start_at))),
    CONSTRAINT chk_work_orders_actual_start_after_created CHECK (((actual_start_at IS NULL) OR (actual_start_at >= created_at))),
    CONSTRAINT chk_work_orders_brigade_by_status CHECK (((status <> ALL (ARRAY['назначена'::text, 'в работе'::text, 'ожидает материалов'::text, 'выполнена'::text, 'закрыта'::text])) OR (brigade_id IS NOT NULL))),
    CONSTRAINT chk_work_orders_description_not_blank CHECK ((btrim(description) <> ''::text)),
    CONSTRAINT chk_work_orders_order_type CHECK ((order_type = ANY (ARRAY['плановая'::text, 'аварийная'::text, 'текущая'::text]))),
    CONSTRAINT chk_work_orders_planned_period CHECK (((planned_start_at IS NULL) OR (planned_end_at IS NULL) OR (planned_end_at > planned_start_at))),
    CONSTRAINT chk_work_orders_planned_start_after_created CHECK (((planned_start_at IS NULL) OR (planned_start_at >= created_at))),
    CONSTRAINT chk_work_orders_priority CHECK ((priority = ANY (ARRAY['низкий'::text, 'средний'::text, 'высокий'::text, 'критический'::text]))),
    CONSTRAINT chk_work_orders_reason_emergency CHECK (((order_type <> 'аварийная'::text) OR (reason IS NOT NULL))),
    CONSTRAINT chk_work_orders_status CHECK ((status = ANY (ARRAY['создана'::text, 'назначена'::text, 'в работе'::text, 'ожидает материалов'::text, 'выполнена'::text, 'закрыта'::text, 'отменена'::text])))
);


ALTER TABLE public.work_orders OWNER TO postgres;

--
-- Name: TABLE work_orders; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.work_orders IS 'Заявки на ТО/ремонт; номер генерируется триггером, статусы — русские строки';


--
-- Name: COLUMN work_orders.number; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.work_orders.number IS 'Уникальный номер Z-<год>-<порядковый номер 4+ цифры>; генерируется trg_work_orders_number при NULL/пустом';


--
-- Name: COLUMN work_orders.status; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.work_orders.status IS 'создана | назначена | в работе | ожидает материалов | выполнена | закрыта | отменена';


--
-- Name: COLUMN work_orders.schedule_id; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.work_orders.schedule_id IS 'Запись графика, из которой создана заявка (не более одной заявки на запись)';


--
-- Name: COLUMN work_orders.planned_start_at; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON COLUMN public.work_orders.planned_start_at IS 'Плановая дата начала; не раньше created_at (проверяется триггером trg_work_orders_dates)';


--
-- Name: workshops; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.workshops (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code character varying(20) NOT NULL,
    name text NOT NULL,
    description text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_workshops_code_not_blank CHECK ((btrim((code)::text) <> ''::text)),
    CONSTRAINT chk_workshops_name_not_blank CHECK ((btrim(name) <> ''::text))
);


ALTER TABLE public.workshops OWNER TO postgres;

--
-- Name: TABLE workshops; Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON TABLE public.workshops IS 'Производственные цеха предприятия (справочник)';


--
-- Name: audit_log id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_log ALTER COLUMN id SET DEFAULT nextval('public.audit_log_id_seq'::regclass);


--
-- Name: equipment_status_history id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.equipment_status_history ALTER COLUMN id SET DEFAULT nextval('public.equipment_status_history_id_seq'::regclass);


--
-- Name: work_order_status_history id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_order_status_history ALTER COLUMN id SET DEFAULT nextval('public.work_order_status_history_id_seq'::regclass);


--
-- Data for Name: audit_log; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.audit_log (id, user_id, entity_type, entity_id, action, old_value, new_value, occurred_at, ip_address) FROM stdin;
1	\N	user	433c917e-f480-4093-bd5b-d10a62650810	создание	\N	{"id": "433c917e-f480-4093-bd5b-d10a62650810", "role": "master", "email": "master1@toir-prof.ru", "phone": "+7 (495) 555-01-04", "is_active": true, "last_name": "Иванов", "first_name": "Иван", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Иванович", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
2	\N	user	93269376-2321-490d-9701-e6b6eaf23763	создание	\N	{"id": "93269376-2321-490d-9701-e6b6eaf23763", "role": "master", "email": "master2@toir-prof.ru", "phone": "+7 (495) 555-01-05", "is_active": true, "last_name": "Петров", "first_name": "Пётр", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Петрович", "workshop_id": "47e26571-ccc2-4a7d-9403-fe6b43ae4714", "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
3	\N	user	760829ce-77ec-4fd2-8852-27548250e4d1	создание	\N	{"id": "760829ce-77ec-4fd2-8852-27548250e4d1", "role": "master", "email": "master3@toir-prof.ru", "phone": "+7 (495) 555-01-06", "is_active": true, "last_name": "Сидоров", "first_name": "Сергей", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Сергеевич", "workshop_id": "c84bb3c2-0b97-4442-b759-ad4c57a1f42c", "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
4	\N	user	31ec1ac4-c760-4685-807d-0083494f96f7	создание	\N	{"id": "31ec1ac4-c760-4685-807d-0083494f96f7", "role": "brigade_member", "email": "worker10@toir-prof.ru", "phone": "+7 (495) 555-01-19", "is_active": true, "last_name": "Крылов", "first_name": "Олег", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Николаевич", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
5	\N	user	a6028627-3ede-4e1e-bc0b-1a5481d84414	создание	\N	{"id": "a6028627-3ede-4e1e-bc0b-1a5481d84414", "role": "brigade_member", "email": "worker9@toir-prof.ru", "phone": "+7 (495) 555-01-18", "is_active": true, "last_name": "Павлов", "first_name": "Денис", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Андреевич", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
6	\N	user	33f18152-cfb1-43b3-8ef1-9cb2252f3002	создание	\N	{"id": "33f18152-cfb1-43b3-8ef1-9cb2252f3002", "role": "brigade_member", "email": "worker8@toir-prof.ru", "phone": "+7 (495) 555-01-17", "is_active": true, "last_name": "Егоров", "first_name": "Илья", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Владимирович", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
7	\N	user	48de8fb6-ca53-4e2d-905d-e33d5f1e544b	создание	\N	{"id": "48de8fb6-ca53-4e2d-905d-e33d5f1e544b", "role": "brigade_member", "email": "worker7@toir-prof.ru", "phone": "+7 (495) 555-01-16", "is_active": true, "last_name": "Фёдоров", "first_name": "Антон", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Сергеевич", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
8	\N	user	4138a924-037c-4823-86a5-3cd4a321c0ec	создание	\N	{"id": "4138a924-037c-4823-86a5-3cd4a321c0ec", "role": "brigade_member", "email": "worker6@toir-prof.ru", "phone": "+7 (495) 555-01-15", "is_active": true, "last_name": "Новиков", "first_name": "Егор", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Дмитриевич", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
9	\N	user	c63b15c2-20da-47f7-826d-9f958a3d7a8c	создание	\N	{"id": "c63b15c2-20da-47f7-826d-9f958a3d7a8c", "role": "brigade_member", "email": "worker5@toir-prof.ru", "phone": "+7 (495) 555-01-14", "is_active": true, "last_name": "Козлов", "first_name": "Роман", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Алексеевич", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
10	\N	user	e81d0b4e-c9f2-454b-afeb-4787a607f334	создание	\N	{"id": "e81d0b4e-c9f2-454b-afeb-4787a607f334", "role": "brigade_member", "email": "worker4@toir-prof.ru", "phone": "+7 (495) 555-01-13", "is_active": true, "last_name": "Лебедев", "first_name": "Максим", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Олегович", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
11	\N	user	bd73d20c-66dd-4e60-a183-0377e4a6b042	создание	\N	{"id": "bd73d20c-66dd-4e60-a183-0377e4a6b042", "role": "brigade_member", "email": "worker3@toir-prof.ru", "phone": "+7 (495) 555-01-12", "is_active": true, "last_name": "Попов", "first_name": "Владимир", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Игоревич", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
12	\N	user	eed0e1fe-6389-4315-beba-0245ed7cb303	создание	\N	{"id": "eed0e1fe-6389-4315-beba-0245ed7cb303", "role": "brigade_member", "email": "worker2@toir-prof.ru", "phone": "+7 (495) 555-01-11", "is_active": true, "last_name": "Смирнов", "first_name": "Николай", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Павлович", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
13	\N	user	e374e5d1-8b41-46be-b883-a0e8a8d75bcd	создание	\N	{"id": "e374e5d1-8b41-46be-b883-a0e8a8d75bcd", "role": "brigade_member", "email": "worker1@toir-prof.ru", "phone": "+7 (495) 555-01-10", "is_active": true, "last_name": "Кузнецов", "first_name": "Андрей", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Сергеевич", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
14	\N	user	01713361-2fa6-4c79-831e-c72b7e7cd2b5	создание	\N	{"id": "01713361-2fa6-4c79-831e-c72b7e7cd2b5", "role": "brigade_member", "email": "brig3@toir-prof.ru", "phone": "+7 (495) 555-01-09", "is_active": true, "last_name": "Волков", "first_name": "Евгений", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Евгеньевич", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
15	\N	user	13dc68ff-7d81-400e-96b2-662886c628a6	создание	\N	{"id": "13dc68ff-7d81-400e-96b2-662886c628a6", "role": "brigade_member", "email": "brig2@toir-prof.ru", "phone": "+7 (495) 555-01-08", "is_active": true, "last_name": "Морозов", "first_name": "Дмитрий", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Дмитриевич", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
16	\N	user	f84ba0f9-9c34-441e-8c5d-4945e67b03c6	создание	\N	{"id": "f84ba0f9-9c34-441e-8c5d-4945e67b03c6", "role": "brigade_member", "email": "brig1@toir-prof.ru", "phone": "+7 (495) 555-01-07", "is_active": true, "last_name": "Соколов", "first_name": "Алексей", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Андреевич", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
17	\N	user	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	создание	\N	{"id": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "role": "engineer", "email": "engineer@toir-prof.ru", "phone": "+7 (495) 555-01-03", "is_active": true, "last_name": "Белов", "first_name": "Иван", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Андреевич", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
18	\N	user	ac5177d9-0a43-4e55-b750-9db37c7c731a	создание	\N	{"id": "ac5177d9-0a43-4e55-b750-9db37c7c731a", "role": "manager", "email": "manager@toir-prof.ru", "phone": "+7 (495) 555-01-02", "is_active": true, "last_name": "Громов", "first_name": "Виктор", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Владимирович", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
19	\N	user	63c3793f-26d7-4103-bbdb-4f50c1e0b6d5	создание	\N	{"id": "63c3793f-26d7-4103-bbdb-4f50c1e0b6d5", "role": "admin", "email": "admin@toir-prof.ru", "phone": "+7 (495) 555-01-01", "is_active": true, "last_name": "Администратор", "first_name": "Александр", "updated_at": "2026-12-15T20:34:29.411346+05:00", "middle_name": "Александрович", "workshop_id": null, "registered_at": "2026-12-15T20:34:29.411346+05:00"}	2026-12-15 20:34:29.411346+05	\N
20	\N	brigade	19d882fc-78a0-4487-9332-19dbda8e0989	создание	\N	{"id": "19d882fc-78a0-4487-9332-19dbda8e0989", "code": "B1", "name": "Бригада №1", "is_active": true, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "specialization": "механики-ремонтники"}	2026-12-15 20:34:29.411346+05	\N
21	\N	brigade	3871239c-ab65-4343-a9b1-049a401e138b	создание	\N	{"id": "3871239c-ab65-4343-a9b1-049a401e138b", "code": "B2", "name": "Бригада №2", "is_active": true, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "workshop_id": "47e26571-ccc2-4a7d-9403-fe6b43ae4714", "specialization": "электрики-сварщики"}	2026-12-15 20:34:29.411346+05	\N
22	\N	brigade	d767579d-6fb9-460e-b10b-4404e845622d	создание	\N	{"id": "d767579d-6fb9-460e-b10b-4404e845622d", "code": "B3", "name": "Бригада №3", "is_active": true, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "workshop_id": "c84bb3c2-0b97-4442-b759-ad4c57a1f42c", "specialization": "электромонтёры-схемщики"}	2026-12-15 20:34:29.411346+05	\N
23	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	cd349989-0001-4eeb-81b0-5aee9cdd1fe8	создание	\N	{"id": "cd349989-0001-4eeb-81b0-5aee9cdd1fe8", "name": "Координатно-расточной станок", "model": "2Е450", "status": "в ремонте", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "2Е450-2016-0912", "warranty_until": "2019-09-12", "commissioned_at": "2016-09-12", "inventory_number": "EQ-005", "decommissioned_at": null, "put_into_operation_at": "2016-09-15"}	2026-12-15 20:34:29.411346+05	\N
24	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	5b4fd68c-f829-48d2-bd96-dc3484329cd0	создание	\N	{"id": "5b4fd68c-f829-48d2-bd96-dc3484329cd0", "name": "Круглошлифовальный станок", "model": "3У131М", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Липецкий станкостроительный завод»", "passport_url": null, "serial_number": "3У131М-2020-0405", "warranty_until": "2023-04-05", "commissioned_at": "2020-04-05", "inventory_number": "EQ-004", "decommissioned_at": null, "put_into_operation_at": "2020-04-08"}	2026-12-15 20:34:29.411346+05	\N
25	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	e24d9afe-40e3-48a9-a57f-b5ef5c6588c2	создание	\N	{"id": "e24d9afe-40e3-48a9-a57f-b5ef5c6588c2", "name": "Горизонтально-расточной станок", "model": "2М614", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Ивановский завод тяжёлого станкостроения»", "passport_url": null, "serial_number": "2М614-2017-1110", "warranty_until": "2020-11-10", "commissioned_at": "2017-11-10", "inventory_number": "EQ-003", "decommissioned_at": null, "put_into_operation_at": "2017-11-13"}	2026-12-15 20:34:29.411346+05	\N
26	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	cb22c821-75e4-4c44-9329-148c04873d23	создание	\N	{"id": "cb22c821-75e4-4c44-9329-148c04873d23", "name": "Вертикально-фрезерный станок", "model": "6Р13Ф3", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Горьковский завод фрезерных станков»", "passport_url": null, "serial_number": "6Р13Ф3-2019-0720", "warranty_until": "2022-07-20", "commissioned_at": "2019-07-20", "inventory_number": "EQ-002", "decommissioned_at": null, "put_into_operation_at": "2019-07-23"}	2026-12-15 20:34:29.411346+05	\N
27	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	751480e0-6adc-4484-b15c-3d6c0b4a0fed	создание	\N	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	2026-12-15 20:34:29.411346+05	\N
28	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	ee00ad97-1585-499d-873d-846a736a4ea1	создание	\N	{"id": "ee00ad97-1585-499d-873d-846a736a4ea1", "name": "Сварочный выпрямитель", "model": "ВДУ-506", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "47e26571-ccc2-4a7d-9403-fe6b43ae4714", "manufacturer": "ООО «Сварочные технологии»", "passport_url": null, "serial_number": "ВДУ506-2021-0905", "warranty_until": "2024-09-05", "commissioned_at": "2021-09-05", "inventory_number": "EQ-010", "decommissioned_at": null, "put_into_operation_at": "2021-09-08"}	2026-12-15 20:34:29.411346+05	\N
29	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	01e48fc6-76ea-415c-b2b1-3acb2798ebbd	создание	\N	{"id": "01e48fc6-76ea-415c-b2b1-3acb2798ebbd", "name": "Установка ТВЧ-закалки", "model": "УЗТ-100", "status": "в простое", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "47e26571-ccc2-4a7d-9403-fe6b43ae4714", "manufacturer": "ООО «Электротерм»", "passport_url": null, "serial_number": "УЗТ100-2017-1120", "warranty_until": "2020-11-20", "commissioned_at": "2017-11-20", "inventory_number": "EQ-009", "decommissioned_at": null, "put_into_operation_at": "2017-11-23"}	2026-12-15 20:34:29.411346+05	\N
30	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	b17245ed-0cc1-48c5-8167-77322e8288cb	создание	\N	{"id": "b17245ed-0cc1-48c5-8167-77322e8288cb", "name": "Печь муфельная", "model": "СНОЛ-1,6.2,5.2,5/9", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "47e26571-ccc2-4a7d-9403-fe6b43ae4714", "manufacturer": "ОАО «Термоприбор»", "passport_url": null, "serial_number": "СНОЛ-2018-0810", "warranty_until": "2021-08-10", "commissioned_at": "2018-08-10", "inventory_number": "EQ-008", "decommissioned_at": null, "put_into_operation_at": "2018-08-13"}	2026-12-15 20:34:29.411346+05	\N
31	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	599721ed-bd9c-4827-8c87-77a4080ee814	создание	\N	{"id": "599721ed-bd9c-4827-8c87-77a4080ee814", "name": "Полуавтомат сварочный", "model": "ПДГ-500", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "47e26571-ccc2-4a7d-9403-fe6b43ae4714", "manufacturer": "ООО «Сварочные технологии»", "passport_url": null, "serial_number": "ПДГ500-2020-0515", "warranty_until": "2023-05-15", "commissioned_at": "2020-05-15", "inventory_number": "EQ-007", "decommissioned_at": null, "put_into_operation_at": "2020-05-18"}	2026-12-15 20:34:29.411346+05	\N
32	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	7d1c2c0d-4ad8-4410-9b0c-4c70703f24f4	создание	\N	{"id": "7d1c2c0d-4ad8-4410-9b0c-4c70703f24f4", "name": "Сварочный автомат", "model": "АДФ-1000", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "47e26571-ccc2-4a7d-9403-fe6b43ae4714", "manufacturer": "ООО «Сварочные технологии»", "passport_url": null, "serial_number": "АДФ1000-2019-0202", "warranty_until": "2022-02-02", "commissioned_at": "2019-02-02", "inventory_number": "EQ-006", "decommissioned_at": null, "put_into_operation_at": "2019-02-05"}	2026-12-15 20:34:29.411346+05	\N
33	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	e8e87e8b-97ee-4086-9cf3-0b6b7ce824a9	создание	\N	{"id": "e8e87e8b-97ee-4086-9cf3-0b6b7ce824a9", "name": "Система управления конвейером", "model": "SCADA-2000", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "c84bb3c2-0b97-4442-b759-ad4c57a1f42c", "manufacturer": "ООО «Автоматика-Пром»", "passport_url": null, "serial_number": "SCADA2000-2021-1212", "warranty_until": "2024-12-12", "commissioned_at": "2021-12-12", "inventory_number": "EQ-015", "decommissioned_at": null, "put_into_operation_at": "2021-12-15"}	2026-12-15 20:34:29.411346+05	\N
34	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	1de031d7-6110-4d80-86a0-cdfbfbc099d0	создание	\N	{"id": "1de031d7-6110-4d80-86a0-cdfbfbc099d0", "name": "Высоковольтный вводной шкаф", "model": "ЯКНО-10", "status": "в ремонте", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "c84bb3c2-0b97-4442-b759-ad4c57a1f42c", "manufacturer": "ОАО «Электротехнический завод»", "passport_url": null, "serial_number": "ЯКНО10-2018-1105", "warranty_until": "2021-11-05", "commissioned_at": "2018-11-05", "inventory_number": "EQ-014", "decommissioned_at": null, "put_into_operation_at": "2018-11-08"}	2026-12-15 20:34:29.411346+05	\N
35	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	41b515c3-a718-4c1c-8bd7-7f1a050a6ca2	создание	\N	{"id": "41b515c3-a718-4c1c-8bd7-7f1a050a6ca2", "name": "Электродвигатель асинхронный", "model": "4А250М4У3", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "c84bb3c2-0b97-4442-b759-ad4c57a1f42c", "manufacturer": "ОАО «Электротехнический завод»", "passport_url": null, "serial_number": "4А250-2020-0310", "warranty_until": "2023-03-10", "commissioned_at": "2020-03-10", "inventory_number": "EQ-013", "decommissioned_at": null, "put_into_operation_at": "2020-03-13"}	2026-12-15 20:34:29.411346+05	\N
36	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	f01e5edf-3df1-4820-bfa7-8ff0ba9bfc23	создание	\N	{"id": "f01e5edf-3df1-4820-bfa7-8ff0ba9bfc23", "name": "Частотный преобразователь", "model": "АИР-132М4", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "c84bb3c2-0b97-4442-b759-ad4c57a1f42c", "manufacturer": "ООО «Привод-Сервис»", "passport_url": null, "serial_number": "АИР132-2019-0820", "warranty_until": "2022-08-20", "commissioned_at": "2019-08-20", "inventory_number": "EQ-012", "decommissioned_at": null, "put_into_operation_at": "2019-08-23"}	2026-12-15 20:34:29.411346+05	\N
37	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	equipment	ed08ff64-31e4-4abe-9d63-12c8676ad902	создание	\N	{"id": "ed08ff64-31e4-4abe-9d63-12c8676ad902", "name": "Трансформатор силовой", "model": "ТМ-400/10", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "c84bb3c2-0b97-4442-b759-ad4c57a1f42c", "manufacturer": "ОАО «Электротехнический завод»", "passport_url": null, "serial_number": "ТМ400-2016-0115", "warranty_until": "2019-01-15", "commissioned_at": "2016-01-15", "inventory_number": "EQ-011", "decommissioned_at": null, "put_into_operation_at": "2016-01-18"}	2026-12-15 20:34:29.411346+05	\N
79	433c917e-f480-4093-bd5b-d10a62650810	work_order_material	e87a2d6d-bb67-48fd-b25f-05c03f78a5ed	создание	\N	{"id": "e87a2d6d-bb67-48fd-b25f-05c03f78a5ed", "total": 650.00, "quantity": 1.000, "unit_price": 650.00, "material_id": "5a0a168f-784d-4652-abac-e4efa974bbfc", "work_order_id": "ac62ba97-0096-424f-9dec-f11fffcc6a57", "written_off_at": "2026-10-20T13:30:00+05:00", "written_off_by": "433c917e-f480-4093-bd5b-d10a62650810"}	2026-12-15 20:34:29.411346+05	\N
38	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_type	b7e590aa-0618-4b9a-aea8-44829db8c1c9	создание	\N	{"id": "b7e590aa-0618-4b9a-aea8-44829db8c1c9", "code": "TO-1", "name": "Ежемесячное ТО", "is_active": true, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "description": "Визуальный осмотр, проверка креплений, смазка, контроль температуры и вибрации, замена расходных материалов (фильтры, масло).", "periodicity_unit": "дни", "periodicity_value": 30, "requires_shutdown": false, "planned_duration_hours": 4.00}	2026-12-15 20:34:29.411346+05	\N
39	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_type	e8b8cc2b-0b72-4111-8534-db0197dff47d	создание	\N	{"id": "e8b8cc2b-0b72-4111-8534-db0197dff47d", "code": "TO-2", "name": "Квартальное ТО", "is_active": true, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "description": "Углублённая диагностика, замеры зазоров, проверка электрооборудования, замена быстроизнашивающихся деталей.", "periodicity_unit": "дни", "periodicity_value": 90, "requires_shutdown": false, "planned_duration_hours": 8.00}	2026-12-15 20:34:29.411346+05	\N
40	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_type	115c3815-90e0-4f7e-af23-9d3cd2df4307	создание	\N	{"id": "115c3815-90e0-4f7e-af23-9d3cd2df4307", "code": "TO-3", "name": "Полугодовое ТО", "is_active": true, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "description": "Полное ТО с частичной разборкой, дефектовка узлов, ремонт мелких неисправностей, калибровка.", "periodicity_unit": "дни", "periodicity_value": 180, "requires_shutdown": true, "planned_duration_hours": 16.00}	2026-12-15 20:34:29.411346+05	\N
41	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_type	46a51c94-e9f3-47f2-a6a3-711759e646c3	создание	\N	{"id": "46a51c94-e9f3-47f2-a6a3-711759e646c3", "code": "TO-4", "name": "Годовое ТО", "is_active": true, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "description": "Капитальное ТО с полной разборкой, заменой изношенных деталей, обновлением ПО (для станков с ЧПУ), испытаниями.", "periodicity_unit": "дни", "periodicity_value": 365, "requires_shutdown": true, "planned_duration_hours": 32.00}	2026-12-15 20:34:29.411346+05	\N
42	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_type	bb8f93af-b58a-4c30-8792-951d7fe813b1	создание	\N	{"id": "bb8f93af-b58a-4c30-8792-951d7fe813b1", "code": "TP", "name": "Текущий ремонт", "is_active": true, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "description": "Устранение внезапных отказов, замена вышедших из строя узлов и деталей, восстановление работоспособности.", "periodicity_unit": null, "periodicity_value": null, "requires_shutdown": true, "planned_duration_hours": 12.00}	2026-12-15 20:34:29.411346+05	\N
43	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_type	02330e07-64c9-4e90-bd31-37512b0c6da2	создание	\N	{"id": "02330e07-64c9-4e90-bd31-37512b0c6da2", "code": "KR", "name": "Капитальный ремонт", "is_active": true, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "description": "Полное восстановление ресурса оборудования с заменой базовых деталей, модернизация, продление срока службы.", "periodicity_unit": null, "periodicity_value": null, "requires_shutdown": true, "planned_duration_hours": 120.00}	2026-12-15 20:34:29.411346+05	\N
44	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	material	a8bf6aa4-a075-446f-aa63-f7ca1479de70	создание	\N	{"id": "a8bf6aa4-a075-446f-aa63-f7ca1479de70", "code": "М-001", "name": "Масло индустриальное И-20", "unit": "л", "price": 380.00, "supplier": "ООО «ПромСнаб»", "is_active": true, "min_stock": 50.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 200.000, "storage_location": "Склад №3"}	2026-12-15 20:34:29.411346+05	\N
45	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	material	4aeda257-d834-480d-8a35-e0363612adf0	создание	\N	{"id": "4aeda257-d834-480d-8a35-e0363612adf0", "code": "М-002", "name": "Смазка Литол-24", "unit": "кг", "price": 450.00, "supplier": "ООО «ПромСнаб»", "is_active": true, "min_stock": 20.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 80.000, "storage_location": "Склад №3"}	2026-12-15 20:34:29.411346+05	\N
46	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	material	5a0a168f-784d-4652-abac-e4efa974bbfc	создание	\N	{"id": "5a0a168f-784d-4652-abac-e4efa974bbfc", "code": "М-003", "name": "Фильтр масляный (16К20)", "unit": "шт", "price": 650.00, "supplier": "ООО «ТехноКомплект»", "is_active": true, "min_stock": 5.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 15.000, "storage_location": "Склад №1"}	2026-12-15 20:34:29.411346+05	\N
47	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	material	4d9a812f-9ba8-46a8-9975-ef9df3b38c89	создание	\N	{"id": "4d9a812f-9ba8-46a8-9975-ef9df3b38c89", "code": "М-004", "name": "Ремень приводной (6Р13Ф3)", "unit": "шт", "price": 890.00, "supplier": "ООО «ТехноКомплект»", "is_active": true, "min_stock": 3.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 10.000, "storage_location": "Склад №1"}	2026-12-15 20:34:29.411346+05	\N
48	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	material	a54184a6-d727-46be-b9ad-b5a0b07d54bf	создание	\N	{"id": "a54184a6-d727-46be-b9ad-b5a0b07d54bf", "code": "М-005", "name": "Подшипник 6-205", "unit": "шт", "price": 420.00, "supplier": "ООО «ПромСнаб»", "is_active": true, "min_stock": 15.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 50.000, "storage_location": "Склад №2"}	2026-12-15 20:34:29.411346+05	\N
49	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	material	d3319295-b15c-41d0-b68c-8db6e25023c3	создание	\N	{"id": "d3319295-b15c-41d0-b68c-8db6e25023c3", "code": "М-006", "name": "Электрод сварочный МР-3", "unit": "кг", "price": 210.00, "supplier": "ООО «СварТех»", "is_active": true, "min_stock": 100.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 300.000, "storage_location": "Склад №4"}	2026-12-15 20:34:29.411346+05	\N
50	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	material	e39cabc1-b98c-472a-a741-28c7df2eeffe	создание	\N	{"id": "e39cabc1-b98c-472a-a741-28c7df2eeffe", "code": "М-007", "name": "Провод ПВС 3х2,5", "unit": "м", "price": 85.00, "supplier": "ООО «ЭлектроСнаб»", "is_active": true, "min_stock": 100.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 500.000, "storage_location": "Склад №2"}	2026-12-15 20:34:29.411346+05	\N
51	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	material	47553a95-d47d-42d9-bc46-cb41ab561407	создание	\N	{"id": "47553a95-d47d-42d9-bc46-cb41ab561407", "code": "М-008", "name": "Термопара ТХК", "unit": "шт", "price": 1250.00, "supplier": "ООО «ТеплоПрибор»", "is_active": true, "min_stock": 5.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 20.000, "storage_location": "Склад №2"}	2026-12-15 20:34:29.411346+05	\N
52	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	material	357e84e7-12e6-4a4d-aaf5-d817b0a68a5a	создание	\N	{"id": "357e84e7-12e6-4a4d-aaf5-d817b0a68a5a", "code": "М-009", "name": "Масло трансформаторное", "unit": "л", "price": 290.00, "supplier": "ООО «ПромСнаб»", "is_active": true, "min_stock": 50.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 150.000, "storage_location": "Склад №3"}	2026-12-15 20:34:29.411346+05	\N
53	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	material	58ca93de-44d9-4de9-a1f5-8f61c607cc70	создание	\N	{"id": "58ca93de-44d9-4de9-a1f5-8f61c607cc70", "code": "М-010", "name": "Изолента ПВХ", "unit": "рул", "price": 60.00, "supplier": "ООО «ЭлектроСнаб»", "is_active": true, "min_stock": 10.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 30.000, "storage_location": "Склад №2"}	2026-12-15 20:34:29.411346+05	\N
54	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	397a44e4-8d19-4aaa-9680-6885b84cb821	создание	\N	{"id": "397a44e4-8d19-4aaa-9680-6885b84cb821", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "planned_date": "2027-12-15", "maintenance_type_id": "46a51c94-e9f3-47f2-a6a3-711759e646c3"}	2026-12-15 20:34:29.411346+05	\N
55	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	1dc5d0e0-7c8d-4a5c-8eed-9b606419ac78	создание	\N	{"id": "1dc5d0e0-7c8d-4a5c-8eed-9b606419ac78", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "planned_date": "2027-05-10", "maintenance_type_id": "115c3815-90e0-4f7e-af23-9d3cd2df4307"}	2026-12-15 20:34:29.411346+05	\N
56	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	23a2b82a-2083-40af-a7ac-7c989594bfa0	создание	\N	{"id": "23a2b82a-2083-40af-a7ac-7c989594bfa0", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "e24d9afe-40e3-48a9-a57f-b5ef5c6588c2", "planned_date": "2027-04-05", "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	2026-12-15 20:34:29.411346+05	\N
57	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	1612454b-3dcf-48aa-bfd7-ee5a032d5752	создание	\N	{"id": "1612454b-3dcf-48aa-bfd7-ee5a032d5752", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "cb22c821-75e4-4c44-9329-148c04873d23", "planned_date": "2027-07-10", "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	2026-12-15 20:34:29.411346+05	\N
58	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	e4c0e21a-61d8-461e-8bd1-ac57e72c2658	создание	\N	{"id": "e4c0e21a-61d8-461e-8bd1-ac57e72c2658", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "planned_date": "2027-01-20", "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	2026-12-15 20:34:29.411346+05	\N
59	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	171c145d-769e-450c-b7b0-c99e7bff717b	создание	\N	{"id": "171c145d-769e-450c-b7b0-c99e7bff717b", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "cb22c821-75e4-4c44-9329-148c04873d23", "planned_date": "2027-01-25", "maintenance_type_id": "b7e590aa-0618-4b9a-aea8-44829db8c1c9"}	2026-12-15 20:34:29.411346+05	\N
60	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	79e330c3-954c-4e31-b240-7a87a149fc88	создание	\N	{"id": "79e330c3-954c-4e31-b240-7a87a149fc88", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "planned_date": "2027-09-10", "maintenance_type_id": "b7e590aa-0618-4b9a-aea8-44829db8c1c9"}	2026-12-15 20:34:29.411346+05	\N
61	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	473c68f9-0768-4f6b-87c2-f5b4b3c83396	создание	\N	{"id": "473c68f9-0768-4f6b-87c2-f5b4b3c83396", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "planned_date": "2027-03-10", "maintenance_type_id": "b7e590aa-0618-4b9a-aea8-44829db8c1c9"}	2026-12-15 20:34:29.411346+05	\N
62	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	b377e811-18e8-46e0-8b43-9e9958ccd8f2	создание	\N	{"id": "b377e811-18e8-46e0-8b43-9e9958ccd8f2", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "3871239c-ab65-4343-a9b1-049a401e138b", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "b17245ed-0cc1-48c5-8167-77322e8288cb", "planned_date": "2027-10-05", "maintenance_type_id": "115c3815-90e0-4f7e-af23-9d3cd2df4307"}	2026-12-15 20:34:29.411346+05	\N
63	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	b2502c09-87db-4531-9e25-40497a915ee2	создание	\N	{"id": "b2502c09-87db-4531-9e25-40497a915ee2", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "3871239c-ab65-4343-a9b1-049a401e138b", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "b17245ed-0cc1-48c5-8167-77322e8288cb", "planned_date": "2027-02-15", "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	2026-12-15 20:34:29.411346+05	\N
64	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	fc6c5b79-997d-47bf-b87d-48185effdf9d	создание	\N	{"id": "fc6c5b79-997d-47bf-b87d-48185effdf9d", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "3871239c-ab65-4343-a9b1-049a401e138b", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "7d1c2c0d-4ad8-4410-9b0c-4c70703f24f4", "planned_date": "2027-08-15", "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	2026-12-15 20:34:29.411346+05	\N
65	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	a2ed5885-de77-4e65-a26c-e7ee8d034b15	создание	\N	{"id": "a2ed5885-de77-4e65-a26c-e7ee8d034b15", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "3871239c-ab65-4343-a9b1-049a401e138b", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "ee00ad97-1585-499d-873d-846a736a4ea1", "planned_date": "2027-04-15", "maintenance_type_id": "b7e590aa-0618-4b9a-aea8-44829db8c1c9"}	2026-12-15 20:34:29.411346+05	\N
66	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	37e0db2c-f054-4101-ad45-9ba6ab9ff591	создание	\N	{"id": "37e0db2c-f054-4101-ad45-9ba6ab9ff591", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "3871239c-ab65-4343-a9b1-049a401e138b", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "b17245ed-0cc1-48c5-8167-77322e8288cb", "planned_date": "2027-05-20", "maintenance_type_id": "b7e590aa-0618-4b9a-aea8-44829db8c1c9"}	2026-12-15 20:34:29.411346+05	\N
67	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	16bc26b3-32c7-43f2-80c8-c1a1a7882d71	создание	\N	{"id": "16bc26b3-32c7-43f2-80c8-c1a1a7882d71", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "3871239c-ab65-4343-a9b1-049a401e138b", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "7d1c2c0d-4ad8-4410-9b0c-4c70703f24f4", "planned_date": "2027-02-05", "maintenance_type_id": "b7e590aa-0618-4b9a-aea8-44829db8c1c9"}	2026-12-15 20:34:29.411346+05	\N
68	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	af06df44-80f1-4219-b969-084e59189472	создание	\N	{"id": "af06df44-80f1-4219-b969-084e59189472", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "d767579d-6fb9-460e-b10b-4404e845622d", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "ed08ff64-31e4-4abe-9d63-12c8676ad902", "planned_date": "2027-11-10", "maintenance_type_id": "115c3815-90e0-4f7e-af23-9d3cd2df4307"}	2026-12-15 20:34:29.411346+05	\N
69	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	833b8624-6384-47a9-b47d-924d8e4133be	создание	\N	{"id": "833b8624-6384-47a9-b47d-924d8e4133be", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "d767579d-6fb9-460e-b10b-4404e845622d", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "41b515c3-a718-4c1c-8bd7-7f1a050a6ca2", "planned_date": "2027-03-25", "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	2026-12-15 20:34:29.411346+05	\N
70	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	d939a716-744a-4ce5-86c0-44e718cdba6a	создание	\N	{"id": "d939a716-744a-4ce5-86c0-44e718cdba6a", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "d767579d-6fb9-460e-b10b-4404e845622d", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "ed08ff64-31e4-4abe-9d63-12c8676ad902", "planned_date": "2027-06-05", "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	2026-12-15 20:34:29.411346+05	\N
71	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	maintenance_schedule	95cc059a-2601-4997-ab70-b39433b198b2	создание	\N	{"id": "95cc059a-2601-4997-ab70-b39433b198b2", "notes": "Плановое ТО по графику на 2027 год (Приложение 6)", "status": "назначено", "brigade_id": "d767579d-6fb9-460e-b10b-4404e845622d", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "completed_at": null, "equipment_id": "ed08ff64-31e4-4abe-9d63-12c8676ad902", "planned_date": "2027-03-20", "maintenance_type_id": "b7e590aa-0618-4b9a-aea8-44829db8c1c9"}	2026-12-15 20:34:29.411346+05	\N
72	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	work_order	ac62ba97-0096-424f-9dec-f11fffcc6a57	создание	\N	{"id": "ac62ba97-0096-424f-9dec-f11fffcc6a57", "number": "Z-2026-0001", "reason": null, "report": null, "status": "создана", "priority": "средний", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": null, "created_at": "2026-10-19T09:00:00+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "order_type": "плановая", "updated_at": "2026-10-19T09:00:00+05:00", "description": "Плановое ТО-2 токарно-винторезного станка 16К20 (демо-заявка за 2026 год)", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-10-20T16:00:00+05:00", "actual_start_at": null, "planned_start_at": "2026-10-20T08:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	2026-12-15 20:34:29.411346+05	\N
101	433c917e-f480-4093-bd5b-d10a62650810	work_order_material	a42931e3-cf7f-4659-a19d-2429ca5d271d	создание	\N	{"id": "a42931e3-cf7f-4659-a19d-2429ca5d271d", "total": 840.00, "quantity": 2.000, "unit_price": 420.00, "material_id": "a54184a6-d727-46be-b9ad-b5a0b07d54bf", "work_order_id": "943c19c4-cdaa-42b1-b39c-a6778c748919", "written_off_at": "2026-12-16T14:31:54.066488+05:00", "written_off_by": "433c917e-f480-4093-bd5b-d10a62650810"}	2026-12-16 14:31:54.066488+05	\N
73	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	work_order	ac62ba97-0096-424f-9dec-f11fffcc6a57	изменение статуса	{"id": "ac62ba97-0096-424f-9dec-f11fffcc6a57", "number": "Z-2026-0001", "reason": null, "report": null, "status": "создана", "priority": "средний", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": null, "created_at": "2026-10-19T09:00:00+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "order_type": "плановая", "updated_at": "2026-10-19T09:00:00+05:00", "description": "Плановое ТО-2 токарно-винторезного станка 16К20 (демо-заявка за 2026 год)", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-10-20T16:00:00+05:00", "actual_start_at": null, "planned_start_at": "2026-10-20T08:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	{"id": "ac62ba97-0096-424f-9dec-f11fffcc6a57", "number": "Z-2026-0001", "reason": null, "report": null, "status": "назначена", "priority": "средний", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-10-19T09:00:00+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "order_type": "плановая", "updated_at": "2026-10-19T10:00:00+05:00", "description": "Плановое ТО-2 токарно-винторезного станка 16К20 (демо-заявка за 2026 год)", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-10-20T16:00:00+05:00", "actual_start_at": null, "planned_start_at": "2026-10-20T08:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	2026-12-15 20:34:29.411346+05	\N
74	433c917e-f480-4093-bd5b-d10a62650810	work_order	ac62ba97-0096-424f-9dec-f11fffcc6a57	изменение статуса	{"id": "ac62ba97-0096-424f-9dec-f11fffcc6a57", "number": "Z-2026-0001", "reason": null, "report": null, "status": "назначена", "priority": "средний", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-10-19T09:00:00+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "order_type": "плановая", "updated_at": "2026-10-19T10:00:00+05:00", "description": "Плановое ТО-2 токарно-винторезного станка 16К20 (демо-заявка за 2026 год)", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-10-20T16:00:00+05:00", "actual_start_at": null, "planned_start_at": "2026-10-20T08:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	{"id": "ac62ba97-0096-424f-9dec-f11fffcc6a57", "number": "Z-2026-0001", "reason": null, "report": null, "status": "в работе", "priority": "средний", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-10-19T09:00:00+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "order_type": "плановая", "updated_at": "2026-10-20T08:00:00+05:00", "description": "Плановое ТО-2 токарно-винторезного станка 16К20 (демо-заявка за 2026 год)", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-10-20T16:00:00+05:00", "actual_start_at": "2026-10-20T08:00:00+05:00", "planned_start_at": "2026-10-20T08:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	2026-12-15 20:34:29.411346+05	\N
75	433c917e-f480-4093-bd5b-d10a62650810	equipment	751480e0-6adc-4484-b15c-3d6c0b4a0fed	изменение статуса	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в ремонте", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	2026-12-15 20:34:29.411346+05	\N
76	433c917e-f480-4093-bd5b-d10a62650810	material	a8bf6aa4-a075-446f-aa63-f7ca1479de70	обновление	{"id": "a8bf6aa4-a075-446f-aa63-f7ca1479de70", "code": "М-001", "name": "Масло индустриальное И-20", "unit": "л", "price": 380.00, "supplier": "ООО «ПромСнаб»", "is_active": true, "min_stock": 50.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 200.000, "storage_location": "Склад №3"}	{"id": "a8bf6aa4-a075-446f-aa63-f7ca1479de70", "code": "М-001", "name": "Масло индустриальное И-20", "unit": "л", "price": 380.00, "supplier": "ООО «ПромСнаб»", "is_active": true, "min_stock": 50.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 190.000, "storage_location": "Склад №3"}	2026-12-15 20:34:29.411346+05	\N
77	433c917e-f480-4093-bd5b-d10a62650810	work_order_material	54951076-3869-4908-b7b3-4d9e54b0224c	создание	\N	{"id": "54951076-3869-4908-b7b3-4d9e54b0224c", "total": 3800.00, "quantity": 10.000, "unit_price": 380.00, "material_id": "a8bf6aa4-a075-446f-aa63-f7ca1479de70", "work_order_id": "ac62ba97-0096-424f-9dec-f11fffcc6a57", "written_off_at": "2026-10-20T13:30:00+05:00", "written_off_by": "433c917e-f480-4093-bd5b-d10a62650810"}	2026-12-15 20:34:29.411346+05	\N
78	433c917e-f480-4093-bd5b-d10a62650810	material	5a0a168f-784d-4652-abac-e4efa974bbfc	обновление	{"id": "5a0a168f-784d-4652-abac-e4efa974bbfc", "code": "М-003", "name": "Фильтр масляный (16К20)", "unit": "шт", "price": 650.00, "supplier": "ООО «ТехноКомплект»", "is_active": true, "min_stock": 5.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 15.000, "storage_location": "Склад №1"}	{"id": "5a0a168f-784d-4652-abac-e4efa974bbfc", "code": "М-003", "name": "Фильтр масляный (16К20)", "unit": "шт", "price": 650.00, "supplier": "ООО «ТехноКомплект»", "is_active": true, "min_stock": 5.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 14.000, "storage_location": "Склад №1"}	2026-12-15 20:34:29.411346+05	\N
80	433c917e-f480-4093-bd5b-d10a62650810	work_order	ac62ba97-0096-424f-9dec-f11fffcc6a57	изменение статуса	{"id": "ac62ba97-0096-424f-9dec-f11fffcc6a57", "number": "Z-2026-0001", "reason": null, "report": null, "status": "в работе", "priority": "средний", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-10-19T09:00:00+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "order_type": "плановая", "updated_at": "2026-10-20T08:00:00+05:00", "description": "Плановое ТО-2 токарно-винторезного станка 16К20 (демо-заявка за 2026 год)", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-10-20T16:00:00+05:00", "actual_start_at": "2026-10-20T08:00:00+05:00", "planned_start_at": "2026-10-20T08:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	{"id": "ac62ba97-0096-424f-9dec-f11fffcc6a57", "number": "Z-2026-0001", "reason": null, "report": "Плановое ТО-2 выполнено в полном объёме: проведены углублённая диагностика, замеры зазоров, проверка электрооборудования, замена масла и масляного фильтра. Замечаний нет.", "status": "выполнена", "priority": "средний", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-10-19T09:00:00+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "order_type": "плановая", "updated_at": "2026-10-20T16:10:00+05:00", "description": "Плановое ТО-2 токарно-винторезного станка 16К20 (демо-заявка за 2026 год)", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": "2026-10-20T16:00:00+05:00", "planned_end_at": "2026-10-20T16:00:00+05:00", "actual_start_at": "2026-10-20T08:00:00+05:00", "planned_start_at": "2026-10-20T08:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	2026-12-15 20:34:29.411346+05	\N
81	433c917e-f480-4093-bd5b-d10a62650810	work_order	ac62ba97-0096-424f-9dec-f11fffcc6a57	изменение статуса	{"id": "ac62ba97-0096-424f-9dec-f11fffcc6a57", "number": "Z-2026-0001", "reason": null, "report": "Плановое ТО-2 выполнено в полном объёме: проведены углублённая диагностика, замеры зазоров, проверка электрооборудования, замена масла и масляного фильтра. Замечаний нет.", "status": "выполнена", "priority": "средний", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-10-19T09:00:00+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "order_type": "плановая", "updated_at": "2026-10-20T16:10:00+05:00", "description": "Плановое ТО-2 токарно-винторезного станка 16К20 (демо-заявка за 2026 год)", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": "2026-10-20T16:00:00+05:00", "planned_end_at": "2026-10-20T16:00:00+05:00", "actual_start_at": "2026-10-20T08:00:00+05:00", "planned_start_at": "2026-10-20T08:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	{"id": "ac62ba97-0096-424f-9dec-f11fffcc6a57", "number": "Z-2026-0001", "reason": null, "report": "Плановое ТО-2 выполнено в полном объёме: проведены углублённая диагностика, замеры зазоров, проверка электрооборудования, замена масла и масляного фильтра. Замечаний нет.", "status": "закрыта", "priority": "средний", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-10-19T09:00:00+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "order_type": "плановая", "updated_at": "2026-10-20T16:30:00+05:00", "description": "Плановое ТО-2 токарно-винторезного станка 16К20 (демо-заявка за 2026 год)", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": "2026-10-20T16:00:00+05:00", "planned_end_at": "2026-10-20T16:00:00+05:00", "actual_start_at": "2026-10-20T08:00:00+05:00", "planned_start_at": "2026-10-20T08:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": "e8b8cc2b-0b72-4111-8534-db0197dff47d"}	2026-12-15 20:34:29.411346+05	\N
82	433c917e-f480-4093-bd5b-d10a62650810	equipment	751480e0-6adc-4484-b15c-3d6c0b4a0fed	изменение статуса	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в ремонте", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	2026-12-15 20:34:29.411346+05	\N
83	433c917e-f480-4093-bd5b-d10a62650810	work_order	48dc5983-de9e-4d82-a886-a765b28b130a	создание	\N	{"id": "48dc5983-de9e-4d82-a886-a765b28b130a", "number": "Z-2026-0002", "reason": "Износ ремня привода, превышение срока эксплуатации", "report": null, "status": "создана", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": null, "created_at": "2026-11-12T08:30:00+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-11-12T08:30:00+05:00", "description": "При работе станка 16К20 оборвался ремень привода, заклинило шпиндель. Требуется замена ремня и ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-11-12T15:00:00+05:00", "actual_start_at": null, "planned_start_at": "2026-11-12T09:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-15 20:34:29.411346+05	\N
84	433c917e-f480-4093-bd5b-d10a62650810	work_order	48dc5983-de9e-4d82-a886-a765b28b130a	изменение статуса	{"id": "48dc5983-de9e-4d82-a886-a765b28b130a", "number": "Z-2026-0002", "reason": "Износ ремня привода, превышение срока эксплуатации", "report": null, "status": "создана", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": null, "created_at": "2026-11-12T08:30:00+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-11-12T08:30:00+05:00", "description": "При работе станка 16К20 оборвался ремень привода, заклинило шпиндель. Требуется замена ремня и ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-11-12T15:00:00+05:00", "actual_start_at": null, "planned_start_at": "2026-11-12T09:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	{"id": "48dc5983-de9e-4d82-a886-a765b28b130a", "number": "Z-2026-0002", "reason": "Износ ремня привода, превышение срока эксплуатации", "report": null, "status": "назначена", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-11-12T08:30:00+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-11-12T08:40:00+05:00", "description": "При работе станка 16К20 оборвался ремень привода, заклинило шпиндель. Требуется замена ремня и ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-11-12T15:00:00+05:00", "actual_start_at": null, "planned_start_at": "2026-11-12T09:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-15 20:34:29.411346+05	\N
85	\N	work_order	48dc5983-de9e-4d82-a886-a765b28b130a	изменение статуса	{"id": "48dc5983-de9e-4d82-a886-a765b28b130a", "number": "Z-2026-0002", "reason": "Износ ремня привода, превышение срока эксплуатации", "report": null, "status": "назначена", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-11-12T08:30:00+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-11-12T08:40:00+05:00", "description": "При работе станка 16К20 оборвался ремень привода, заклинило шпиндель. Требуется замена ремня и ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-11-12T15:00:00+05:00", "actual_start_at": null, "planned_start_at": "2026-11-12T09:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	{"id": "48dc5983-de9e-4d82-a886-a765b28b130a", "number": "Z-2026-0002", "reason": "Износ ремня привода, превышение срока эксплуатации", "report": null, "status": "в работе", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-11-12T08:30:00+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-11-12T09:00:00+05:00", "description": "При работе станка 16К20 оборвался ремень привода, заклинило шпиндель. Требуется замена ремня и ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-11-12T15:00:00+05:00", "actual_start_at": "2026-11-12T09:00:00+05:00", "planned_start_at": "2026-11-12T09:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-15 20:34:29.411346+05	\N
86	\N	equipment	751480e0-6adc-4484-b15c-3d6c0b4a0fed	изменение статуса	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в ремонте", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	2026-12-15 20:34:29.411346+05	\N
87	\N	material	4d9a812f-9ba8-46a8-9975-ef9df3b38c89	обновление	{"id": "4d9a812f-9ba8-46a8-9975-ef9df3b38c89", "code": "М-004", "name": "Ремень приводной (6Р13Ф3)", "unit": "шт", "price": 890.00, "supplier": "ООО «ТехноКомплект»", "is_active": true, "min_stock": 3.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 10.000, "storage_location": "Склад №1"}	{"id": "4d9a812f-9ba8-46a8-9975-ef9df3b38c89", "code": "М-004", "name": "Ремень приводной (6Р13Ф3)", "unit": "шт", "price": 890.00, "supplier": "ООО «ТехноКомплект»", "is_active": true, "min_stock": 3.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 9.000, "storage_location": "Склад №1"}	2026-12-15 20:34:29.411346+05	\N
88	\N	work_order_material	cf8e3689-ac07-4d25-883e-585ee09d07d1	создание	\N	{"id": "cf8e3689-ac07-4d25-883e-585ee09d07d1", "total": 890.00, "quantity": 1.000, "unit_price": 890.00, "material_id": "4d9a812f-9ba8-46a8-9975-ef9df3b38c89", "work_order_id": "48dc5983-de9e-4d82-a886-a765b28b130a", "written_off_at": "2026-11-12T12:00:00+05:00", "written_off_by": null}	2026-12-15 20:34:29.411346+05	\N
89	\N	material	a54184a6-d727-46be-b9ad-b5a0b07d54bf	обновление	{"id": "a54184a6-d727-46be-b9ad-b5a0b07d54bf", "code": "М-005", "name": "Подшипник 6-205", "unit": "шт", "price": 420.00, "supplier": "ООО «ПромСнаб»", "is_active": true, "min_stock": 15.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 50.000, "storage_location": "Склад №2"}	{"id": "a54184a6-d727-46be-b9ad-b5a0b07d54bf", "code": "М-005", "name": "Подшипник 6-205", "unit": "шт", "price": 420.00, "supplier": "ООО «ПромСнаб»", "is_active": true, "min_stock": 15.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 48.000, "storage_location": "Склад №2"}	2026-12-15 20:34:29.411346+05	\N
90	\N	work_order_material	36169431-00d6-4578-8096-25368ad9911b	создание	\N	{"id": "36169431-00d6-4578-8096-25368ad9911b", "total": 840.00, "quantity": 2.000, "unit_price": 420.00, "material_id": "a54184a6-d727-46be-b9ad-b5a0b07d54bf", "work_order_id": "48dc5983-de9e-4d82-a886-a765b28b130a", "written_off_at": "2026-11-12T12:00:00+05:00", "written_off_by": null}	2026-12-15 20:34:29.411346+05	\N
107	433c917e-f480-4093-bd5b-d10a62650810	work_order	fc9d3c47-154b-4f62-9ade-1c60e4b08271	изменение статуса	{"id": "fc9d3c47-154b-4f62-9ade-1c60e4b08271", "number": "Z-2026-0004", "reason": "Тест", "report": null, "status": "назначена", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "3871239c-ab65-4343-a9b1-049a401e138b", "created_at": "2026-12-16T14:37:58.569662+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:38:11.435908+05:00", "description": "Тест остатков", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-12-16T18:47:00+05:00", "actual_start_at": null, "planned_start_at": "2026-12-16T14:47:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	{"id": "fc9d3c47-154b-4f62-9ade-1c60e4b08271", "number": "Z-2026-0004", "reason": "Тест", "report": null, "status": "в работе", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "3871239c-ab65-4343-a9b1-049a401e138b", "created_at": "2026-12-16T14:37:58.569662+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:38:14.54652+05:00", "description": "Тест остатков", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-12-16T18:47:00+05:00", "actual_start_at": "2026-12-16T14:38:14.558814+05:00", "planned_start_at": "2026-12-16T14:47:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-16 14:38:14.54652+05	\N
91	\N	work_order	48dc5983-de9e-4d82-a886-a765b28b130a	изменение статуса	{"id": "48dc5983-de9e-4d82-a886-a765b28b130a", "number": "Z-2026-0002", "reason": "Износ ремня привода, превышение срока эксплуатации", "report": null, "status": "в работе", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-11-12T08:30:00+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-11-12T09:00:00+05:00", "description": "При работе станка 16К20 оборвался ремень привода, заклинило шпиндель. Требуется замена ремня и ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-11-12T15:00:00+05:00", "actual_start_at": "2026-11-12T09:00:00+05:00", "planned_start_at": "2026-11-12T09:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	{"id": "48dc5983-de9e-4d82-a886-a765b28b130a", "number": "Z-2026-0002", "reason": "Износ ремня привода, превышение срока эксплуатации", "report": "Заменён ремень привода, выполнена ревизия шпинделя, заменены подшипники 6-205 (2 шт.). Станок проверен под нагрузкой, замечаний нет.", "status": "выполнена", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-11-12T08:30:00+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-11-12T13:00:00+05:00", "description": "При работе станка 16К20 оборвался ремень привода, заклинило шпиндель. Требуется замена ремня и ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": "2026-11-12T13:00:00+05:00", "planned_end_at": "2026-11-12T15:00:00+05:00", "actual_start_at": "2026-11-12T09:00:00+05:00", "planned_start_at": "2026-11-12T09:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-15 20:34:29.411346+05	\N
92	433c917e-f480-4093-bd5b-d10a62650810	work_order	48dc5983-de9e-4d82-a886-a765b28b130a	изменение статуса	{"id": "48dc5983-de9e-4d82-a886-a765b28b130a", "number": "Z-2026-0002", "reason": "Износ ремня привода, превышение срока эксплуатации", "report": "Заменён ремень привода, выполнена ревизия шпинделя, заменены подшипники 6-205 (2 шт.). Станок проверен под нагрузкой, замечаний нет.", "status": "выполнена", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-11-12T08:30:00+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-11-12T13:00:00+05:00", "description": "При работе станка 16К20 оборвался ремень привода, заклинило шпиндель. Требуется замена ремня и ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": "2026-11-12T13:00:00+05:00", "planned_end_at": "2026-11-12T15:00:00+05:00", "actual_start_at": "2026-11-12T09:00:00+05:00", "planned_start_at": "2026-11-12T09:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	{"id": "48dc5983-de9e-4d82-a886-a765b28b130a", "number": "Z-2026-0002", "reason": "Износ ремня привода, превышение срока эксплуатации", "report": "Заменён ремень привода, выполнена ревизия шпинделя, заменены подшипники 6-205 (2 шт.). Станок проверен под нагрузкой, замечаний нет.", "status": "закрыта", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-11-12T08:30:00+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-11-12T13:30:00+05:00", "description": "При работе станка 16К20 оборвался ремень привода, заклинило шпиндель. Требуется замена ремня и ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": "2026-11-12T13:00:00+05:00", "planned_end_at": "2026-11-12T15:00:00+05:00", "actual_start_at": "2026-11-12T09:00:00+05:00", "planned_start_at": "2026-11-12T09:00:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-15 20:34:29.411346+05	\N
93	433c917e-f480-4093-bd5b-d10a62650810	equipment	751480e0-6adc-4484-b15c-3d6c0b4a0fed	изменение статуса	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в ремонте", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	2026-12-15 20:34:29.411346+05	\N
94	433c917e-f480-4093-bd5b-d10a62650810	work_order	943c19c4-cdaa-42b1-b39c-a6778c748919	создание	\N	{"id": "943c19c4-cdaa-42b1-b39c-a6778c748919", "number": "Z-2026-0003", "reason": "Износ ремня привода", "report": null, "status": "создана", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": null, "created_at": "2026-12-16T14:28:18.656755+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:28:18.656755+05:00", "description": "Обрыв приводного ремня, ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-12-16T18:37:00+05:00", "actual_start_at": null, "planned_start_at": "2026-12-16T14:37:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-16 14:28:18.656755+05	\N
108	433c917e-f480-4093-bd5b-d10a62650810	equipment	751480e0-6adc-4484-b15c-3d6c0b4a0fed	изменение статуса	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-16T14:33:36.595372+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в ремонте", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-16T14:38:14.54652+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	2026-12-16 14:38:14.54652+05	\N
95	433c917e-f480-4093-bd5b-d10a62650810	work_order	943c19c4-cdaa-42b1-b39c-a6778c748919	изменение статуса	{"id": "943c19c4-cdaa-42b1-b39c-a6778c748919", "number": "Z-2026-0003", "reason": "Износ ремня привода", "report": null, "status": "создана", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": null, "created_at": "2026-12-16T14:28:18.656755+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:28:18.656755+05:00", "description": "Обрыв приводного ремня, ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-12-16T18:37:00+05:00", "actual_start_at": null, "planned_start_at": "2026-12-16T14:37:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	{"id": "943c19c4-cdaa-42b1-b39c-a6778c748919", "number": "Z-2026-0003", "reason": "Износ ремня привода", "report": null, "status": "назначена", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-16T14:28:18.656755+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:29:53.78768+05:00", "description": "Обрыв приводного ремня, ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-12-16T18:37:00+05:00", "actual_start_at": null, "planned_start_at": "2026-12-16T14:37:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-16 14:29:53.78768+05	\N
96	433c917e-f480-4093-bd5b-d10a62650810	work_order	943c19c4-cdaa-42b1-b39c-a6778c748919	изменение статуса	{"id": "943c19c4-cdaa-42b1-b39c-a6778c748919", "number": "Z-2026-0003", "reason": "Износ ремня привода", "report": null, "status": "назначена", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-16T14:28:18.656755+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:29:53.78768+05:00", "description": "Обрыв приводного ремня, ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-12-16T18:37:00+05:00", "actual_start_at": null, "planned_start_at": "2026-12-16T14:37:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	{"id": "943c19c4-cdaa-42b1-b39c-a6778c748919", "number": "Z-2026-0003", "reason": "Износ ремня привода", "report": null, "status": "в работе", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-16T14:28:18.656755+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:30:01.854806+05:00", "description": "Обрыв приводного ремня, ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-12-16T18:37:00+05:00", "actual_start_at": "2026-12-16T14:30:01.862599+05:00", "planned_start_at": "2026-12-16T14:37:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-16 14:30:01.854806+05	\N
97	433c917e-f480-4093-bd5b-d10a62650810	equipment	751480e0-6adc-4484-b15c-3d6c0b4a0fed	изменение статуса	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-15T20:34:29.411346+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в ремонте", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-16T14:30:01.854806+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	2026-12-16 14:30:01.854806+05	\N
98	433c917e-f480-4093-bd5b-d10a62650810	material	4d9a812f-9ba8-46a8-9975-ef9df3b38c89	обновление	{"id": "4d9a812f-9ba8-46a8-9975-ef9df3b38c89", "code": "М-004", "name": "Ремень приводной (6Р13Ф3)", "unit": "шт", "price": 890.00, "supplier": "ООО «ТехноКомплект»", "is_active": true, "min_stock": 3.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 9.000, "storage_location": "Склад №1"}	{"id": "4d9a812f-9ba8-46a8-9975-ef9df3b38c89", "code": "М-004", "name": "Ремень приводной (6Р13Ф3)", "unit": "шт", "price": 890.00, "supplier": "ООО «ТехноКомплект»", "is_active": true, "min_stock": 3.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-16T14:31:54.066488+05:00", "stock_quantity": 8.000, "storage_location": "Склад №1"}	2026-12-16 14:31:54.066488+05	\N
99	433c917e-f480-4093-bd5b-d10a62650810	work_order_material	8c6679d6-2bbb-4f68-9c09-5d8ac6b94bbf	создание	\N	{"id": "8c6679d6-2bbb-4f68-9c09-5d8ac6b94bbf", "total": 890.00, "quantity": 1.000, "unit_price": 890.00, "material_id": "4d9a812f-9ba8-46a8-9975-ef9df3b38c89", "work_order_id": "943c19c4-cdaa-42b1-b39c-a6778c748919", "written_off_at": "2026-12-16T14:31:54.066488+05:00", "written_off_by": "433c917e-f480-4093-bd5b-d10a62650810"}	2026-12-16 14:31:54.066488+05	\N
100	433c917e-f480-4093-bd5b-d10a62650810	material	a54184a6-d727-46be-b9ad-b5a0b07d54bf	обновление	{"id": "a54184a6-d727-46be-b9ad-b5a0b07d54bf", "code": "М-005", "name": "Подшипник 6-205", "unit": "шт", "price": 420.00, "supplier": "ООО «ПромСнаб»", "is_active": true, "min_stock": 15.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-15T20:34:29.411346+05:00", "stock_quantity": 48.000, "storage_location": "Склад №2"}	{"id": "a54184a6-d727-46be-b9ad-b5a0b07d54bf", "code": "М-005", "name": "Подшипник 6-205", "unit": "шт", "price": 420.00, "supplier": "ООО «ПромСнаб»", "is_active": true, "min_stock": 15.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-16T14:31:54.066488+05:00", "stock_quantity": 46.000, "storage_location": "Склад №2"}	2026-12-16 14:31:54.066488+05	\N
102	433c917e-f480-4093-bd5b-d10a62650810	work_order	943c19c4-cdaa-42b1-b39c-a6778c748919	изменение статуса	{"id": "943c19c4-cdaa-42b1-b39c-a6778c748919", "number": "Z-2026-0003", "reason": "Износ ремня привода", "report": null, "status": "в работе", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-16T14:28:18.656755+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:30:01.854806+05:00", "description": "Обрыв приводного ремня, ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-12-16T18:37:00+05:00", "actual_start_at": "2026-12-16T14:30:01.862599+05:00", "planned_start_at": "2026-12-16T14:37:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	{"id": "943c19c4-cdaa-42b1-b39c-a6778c748919", "number": "Z-2026-0003", "reason": "Износ ремня привода", "report": "Заменён приводной ремень и подшипник шпинделя, проведена проверка", "status": "выполнена", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-16T14:28:18.656755+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:31:54.066488+05:00", "description": "Обрыв приводного ремня, ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": "2026-12-16T14:31:54.416123+05:00", "planned_end_at": "2026-12-16T18:37:00+05:00", "actual_start_at": "2026-12-16T14:30:01.862599+05:00", "planned_start_at": "2026-12-16T14:37:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-16 14:31:54.066488+05	\N
103	433c917e-f480-4093-bd5b-d10a62650810	work_order	943c19c4-cdaa-42b1-b39c-a6778c748919	изменение статуса	{"id": "943c19c4-cdaa-42b1-b39c-a6778c748919", "number": "Z-2026-0003", "reason": "Износ ремня привода", "report": "Заменён приводной ремень и подшипник шпинделя, проведена проверка", "status": "выполнена", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-16T14:28:18.656755+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:31:54.066488+05:00", "description": "Обрыв приводного ремня, ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": "2026-12-16T14:31:54.416123+05:00", "planned_end_at": "2026-12-16T18:37:00+05:00", "actual_start_at": "2026-12-16T14:30:01.862599+05:00", "planned_start_at": "2026-12-16T14:37:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	{"id": "943c19c4-cdaa-42b1-b39c-a6778c748919", "number": "Z-2026-0003", "reason": "Износ ремня привода", "report": "Заменён приводной ремень и подшипник шпинделя, проведена проверка", "status": "закрыта", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "19d882fc-78a0-4487-9332-19dbda8e0989", "created_at": "2026-12-16T14:28:18.656755+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:33:36.595372+05:00", "description": "Обрыв приводного ремня, ревизия шпинделя", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": "2026-12-16T14:31:54.416123+05:00", "planned_end_at": "2026-12-16T18:37:00+05:00", "actual_start_at": "2026-12-16T14:30:01.862599+05:00", "planned_start_at": "2026-12-16T14:37:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-16 14:33:36.595372+05	\N
104	433c917e-f480-4093-bd5b-d10a62650810	equipment	751480e0-6adc-4484-b15c-3d6c0b4a0fed	изменение статуса	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в ремонте", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-16T14:30:01.854806+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	{"id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "name": "Токарно-винторезный станок", "model": "16К20", "status": "в работе", "created_at": "2026-12-15T20:34:29.411346+05:00", "created_by": "91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d", "updated_at": "2026-12-16T14:33:36.595372+05:00", "updated_by": "433c917e-f480-4093-bd5b-d10a62650810", "workshop_id": "db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7", "manufacturer": "ОАО «Московский станкостроительный завод»", "passport_url": null, "serial_number": "16К20-2018-0315", "warranty_until": "2021-03-15", "commissioned_at": "2018-03-15", "inventory_number": "EQ-001", "decommissioned_at": null, "put_into_operation_at": "2018-03-18"}	2026-12-16 14:33:36.595372+05	\N
105	433c917e-f480-4093-bd5b-d10a62650810	work_order	fc9d3c47-154b-4f62-9ade-1c60e4b08271	создание	\N	{"id": "fc9d3c47-154b-4f62-9ade-1c60e4b08271", "number": "Z-2026-0004", "reason": "Тест", "report": null, "status": "создана", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": null, "created_at": "2026-12-16T14:37:58.569662+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:37:58.569662+05:00", "description": "Тест остатков", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-12-16T18:47:00+05:00", "actual_start_at": null, "planned_start_at": "2026-12-16T14:47:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-16 14:37:58.569662+05	\N
106	433c917e-f480-4093-bd5b-d10a62650810	work_order	fc9d3c47-154b-4f62-9ade-1c60e4b08271	изменение статуса	{"id": "fc9d3c47-154b-4f62-9ade-1c60e4b08271", "number": "Z-2026-0004", "reason": "Тест", "report": null, "status": "создана", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": null, "created_at": "2026-12-16T14:37:58.569662+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:37:58.569662+05:00", "description": "Тест остатков", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-12-16T18:47:00+05:00", "actual_start_at": null, "planned_start_at": "2026-12-16T14:47:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	{"id": "fc9d3c47-154b-4f62-9ade-1c60e4b08271", "number": "Z-2026-0004", "reason": "Тест", "report": null, "status": "назначена", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "3871239c-ab65-4343-a9b1-049a401e138b", "created_at": "2026-12-16T14:37:58.569662+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:38:11.435908+05:00", "description": "Тест остатков", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-12-16T18:47:00+05:00", "actual_start_at": null, "planned_start_at": "2026-12-16T14:47:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-16 14:38:11.435908+05	\N
109	433c917e-f480-4093-bd5b-d10a62650810	material	4d9a812f-9ba8-46a8-9975-ef9df3b38c89	обновление	{"id": "4d9a812f-9ba8-46a8-9975-ef9df3b38c89", "code": "М-004", "name": "Ремень приводной (6Р13Ф3)", "unit": "шт", "price": 890.00, "supplier": "ООО «ТехноКомплект»", "is_active": true, "min_stock": 3.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-16T14:31:54.066488+05:00", "stock_quantity": 8.000, "storage_location": "Склад №1"}	{"id": "4d9a812f-9ba8-46a8-9975-ef9df3b38c89", "code": "М-004", "name": "Ремень приводной (6Р13Ф3)", "unit": "шт", "price": 890.00, "supplier": "ООО «ТехноКомплект»", "is_active": true, "min_stock": 3.000, "created_at": "2026-12-15T20:34:29.411346+05:00", "updated_at": "2026-12-16T14:38:40.474327+05:00", "stock_quantity": 2.000, "storage_location": "Склад №1"}	2026-12-16 14:38:40.474327+05	\N
110	433c917e-f480-4093-bd5b-d10a62650810	work_order_material	52c2c0f0-f913-4595-8a8a-1dfcaadc30f0	создание	\N	{"id": "52c2c0f0-f913-4595-8a8a-1dfcaadc30f0", "total": 5340.00, "quantity": 6.000, "unit_price": 890.00, "material_id": "4d9a812f-9ba8-46a8-9975-ef9df3b38c89", "work_order_id": "fc9d3c47-154b-4f62-9ade-1c60e4b08271", "written_off_at": "2026-12-16T14:38:40.474327+05:00", "written_off_by": "433c917e-f480-4093-bd5b-d10a62650810"}	2026-12-16 14:38:40.474327+05	\N
111	433c917e-f480-4093-bd5b-d10a62650810	work_order	fc9d3c47-154b-4f62-9ade-1c60e4b08271	изменение статуса	{"id": "fc9d3c47-154b-4f62-9ade-1c60e4b08271", "number": "Z-2026-0004", "reason": "Тест", "report": null, "status": "в работе", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "3871239c-ab65-4343-a9b1-049a401e138b", "created_at": "2026-12-16T14:37:58.569662+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:38:14.54652+05:00", "description": "Тест остатков", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": null, "planned_end_at": "2026-12-16T18:47:00+05:00", "actual_start_at": "2026-12-16T14:38:14.558814+05:00", "planned_start_at": "2026-12-16T14:47:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	{"id": "fc9d3c47-154b-4f62-9ade-1c60e4b08271", "number": "Z-2026-0004", "reason": "Тест", "report": "Работа выполнена в полном объеме", "status": "выполнена", "priority": "высокий", "master_id": "433c917e-f480-4093-bd5b-d10a62650810", "brigade_id": "3871239c-ab65-4343-a9b1-049a401e138b", "created_at": "2026-12-16T14:37:58.569662+05:00", "created_by": "433c917e-f480-4093-bd5b-d10a62650810", "order_type": "аварийная", "updated_at": "2026-12-16T14:38:40.474327+05:00", "description": "Тест остатков", "schedule_id": null, "equipment_id": "751480e0-6adc-4484-b15c-3d6c0b4a0fed", "actual_end_at": "2026-12-16T14:38:40.587521+05:00", "planned_end_at": "2026-12-16T18:47:00+05:00", "actual_start_at": "2026-12-16T14:38:14.558814+05:00", "planned_start_at": "2026-12-16T14:47:00+05:00", "cancellation_reason": null, "maintenance_type_id": null}	2026-12-16 14:38:40.474327+05	\N
\.


--
-- Data for Name: brigade_members; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.brigade_members (brigade_id, user_id, is_foreman, joined_at) FROM stdin;
19d882fc-78a0-4487-9332-19dbda8e0989	f84ba0f9-9c34-441e-8c5d-4945e67b03c6	t	2026-12-15 20:34:29.411346+05
19d882fc-78a0-4487-9332-19dbda8e0989	e374e5d1-8b41-46be-b883-a0e8a8d75bcd	f	2026-12-15 20:34:29.411346+05
19d882fc-78a0-4487-9332-19dbda8e0989	e81d0b4e-c9f2-454b-afeb-4787a607f334	f	2026-12-15 20:34:29.411346+05
19d882fc-78a0-4487-9332-19dbda8e0989	48de8fb6-ca53-4e2d-905d-e33d5f1e544b	f	2026-12-15 20:34:29.411346+05
3871239c-ab65-4343-a9b1-049a401e138b	13dc68ff-7d81-400e-96b2-662886c628a6	t	2026-12-15 20:34:29.411346+05
3871239c-ab65-4343-a9b1-049a401e138b	eed0e1fe-6389-4315-beba-0245ed7cb303	f	2026-12-15 20:34:29.411346+05
3871239c-ab65-4343-a9b1-049a401e138b	c63b15c2-20da-47f7-826d-9f958a3d7a8c	f	2026-12-15 20:34:29.411346+05
3871239c-ab65-4343-a9b1-049a401e138b	33f18152-cfb1-43b3-8ef1-9cb2252f3002	f	2026-12-15 20:34:29.411346+05
3871239c-ab65-4343-a9b1-049a401e138b	a6028627-3ede-4e1e-bc0b-1a5481d84414	f	2026-12-15 20:34:29.411346+05
d767579d-6fb9-460e-b10b-4404e845622d	01713361-2fa6-4c79-831e-c72b7e7cd2b5	t	2026-12-15 20:34:29.411346+05
d767579d-6fb9-460e-b10b-4404e845622d	bd73d20c-66dd-4e60-a183-0377e4a6b042	f	2026-12-15 20:34:29.411346+05
d767579d-6fb9-460e-b10b-4404e845622d	4138a924-037c-4823-86a5-3cd4a321c0ec	f	2026-12-15 20:34:29.411346+05
d767579d-6fb9-460e-b10b-4404e845622d	31ec1ac4-c760-4685-807d-0083494f96f7	f	2026-12-15 20:34:29.411346+05
\.


--
-- Data for Name: brigades; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.brigades (id, code, name, specialization, workshop_id, is_active, created_at, updated_at) FROM stdin;
19d882fc-78a0-4487-9332-19dbda8e0989	B1	Бригада №1	механики-ремонтники	db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
3871239c-ab65-4343-a9b1-049a401e138b	B2	Бригада №2	электрики-сварщики	47e26571-ccc2-4a7d-9403-fe6b43ae4714	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
d767579d-6fb9-460e-b10b-4404e845622d	B3	Бригада №3	электромонтёры-схемщики	c84bb3c2-0b97-4442-b759-ad4c57a1f42c	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
\.


--
-- Data for Name: equipment; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.equipment (id, inventory_number, name, model, serial_number, manufacturer, warranty_until, passport_url, workshop_id, status, commissioned_at, put_into_operation_at, decommissioned_at, created_by, updated_by, created_at, updated_at) FROM stdin;
cd349989-0001-4eeb-81b0-5aee9cdd1fe8	EQ-005	Координатно-расточной станок	2Е450	2Е450-2016-0912	ОАО «Московский станкостроительный завод»	2019-09-12	\N	db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7	в ремонте	2016-09-12	2016-09-15	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
5b4fd68c-f829-48d2-bd96-dc3484329cd0	EQ-004	Круглошлифовальный станок	3У131М	3У131М-2020-0405	ОАО «Липецкий станкостроительный завод»	2023-04-05	\N	db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7	в работе	2020-04-05	2020-04-08	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
e24d9afe-40e3-48a9-a57f-b5ef5c6588c2	EQ-003	Горизонтально-расточной станок	2М614	2М614-2017-1110	ОАО «Ивановский завод тяжёлого станкостроения»	2020-11-10	\N	db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7	в работе	2017-11-10	2017-11-13	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
cb22c821-75e4-4c44-9329-148c04873d23	EQ-002	Вертикально-фрезерный станок	6Р13Ф3	6Р13Ф3-2019-0720	ОАО «Горьковский завод фрезерных станков»	2022-07-20	\N	db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7	в работе	2019-07-20	2019-07-23	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
ee00ad97-1585-499d-873d-846a736a4ea1	EQ-010	Сварочный выпрямитель	ВДУ-506	ВДУ506-2021-0905	ООО «Сварочные технологии»	2024-09-05	\N	47e26571-ccc2-4a7d-9403-fe6b43ae4714	в работе	2021-09-05	2021-09-08	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
01e48fc6-76ea-415c-b2b1-3acb2798ebbd	EQ-009	Установка ТВЧ-закалки	УЗТ-100	УЗТ100-2017-1120	ООО «Электротерм»	2020-11-20	\N	47e26571-ccc2-4a7d-9403-fe6b43ae4714	в простое	2017-11-20	2017-11-23	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
b17245ed-0cc1-48c5-8167-77322e8288cb	EQ-008	Печь муфельная	СНОЛ-1,6.2,5.2,5/9	СНОЛ-2018-0810	ОАО «Термоприбор»	2021-08-10	\N	47e26571-ccc2-4a7d-9403-fe6b43ae4714	в работе	2018-08-10	2018-08-13	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
599721ed-bd9c-4827-8c87-77a4080ee814	EQ-007	Полуавтомат сварочный	ПДГ-500	ПДГ500-2020-0515	ООО «Сварочные технологии»	2023-05-15	\N	47e26571-ccc2-4a7d-9403-fe6b43ae4714	в работе	2020-05-15	2020-05-18	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
7d1c2c0d-4ad8-4410-9b0c-4c70703f24f4	EQ-006	Сварочный автомат	АДФ-1000	АДФ1000-2019-0202	ООО «Сварочные технологии»	2022-02-02	\N	47e26571-ccc2-4a7d-9403-fe6b43ae4714	в работе	2019-02-02	2019-02-05	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
e8e87e8b-97ee-4086-9cf3-0b6b7ce824a9	EQ-015	Система управления конвейером	SCADA-2000	SCADA2000-2021-1212	ООО «Автоматика-Пром»	2024-12-12	\N	c84bb3c2-0b97-4442-b759-ad4c57a1f42c	в работе	2021-12-12	2021-12-15	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
1de031d7-6110-4d80-86a0-cdfbfbc099d0	EQ-014	Высоковольтный вводной шкаф	ЯКНО-10	ЯКНО10-2018-1105	ОАО «Электротехнический завод»	2021-11-05	\N	c84bb3c2-0b97-4442-b759-ad4c57a1f42c	в ремонте	2018-11-05	2018-11-08	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
41b515c3-a718-4c1c-8bd7-7f1a050a6ca2	EQ-013	Электродвигатель асинхронный	4А250М4У3	4А250-2020-0310	ОАО «Электротехнический завод»	2023-03-10	\N	c84bb3c2-0b97-4442-b759-ad4c57a1f42c	в работе	2020-03-10	2020-03-13	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
f01e5edf-3df1-4820-bfa7-8ff0ba9bfc23	EQ-012	Частотный преобразователь	АИР-132М4	АИР132-2019-0820	ООО «Привод-Сервис»	2022-08-20	\N	c84bb3c2-0b97-4442-b759-ad4c57a1f42c	в работе	2019-08-20	2019-08-23	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
ed08ff64-31e4-4abe-9d63-12c8676ad902	EQ-011	Трансформатор силовой	ТМ-400/10	ТМ400-2016-0115	ОАО «Электротехнический завод»	2019-01-15	\N	c84bb3c2-0b97-4442-b759-ad4c57a1f42c	в работе	2016-01-15	2016-01-18	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
751480e0-6adc-4484-b15c-3d6c0b4a0fed	EQ-001	Токарно-винторезный станок	16К20	16К20-2018-0315	ОАО «Московский станкостроительный завод»	2021-03-15	\N	db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7	в ремонте	2018-03-15	2018-03-18	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	433c917e-f480-4093-bd5b-d10a62650810	2026-12-15 20:34:29.411346+05	2026-12-16 14:38:14.54652+05
\.


--
-- Data for Name: equipment_status_history; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.equipment_status_history (id, equipment_id, old_status, new_status, changed_at, changed_by, work_order_id, reason) FROM stdin;
1	cd349989-0001-4eeb-81b0-5aee9cdd1fe8	\N	в ремонте	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
2	5b4fd68c-f829-48d2-bd96-dc3484329cd0	\N	в работе	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
3	e24d9afe-40e3-48a9-a57f-b5ef5c6588c2	\N	в работе	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
4	cb22c821-75e4-4c44-9329-148c04873d23	\N	в работе	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
5	751480e0-6adc-4484-b15c-3d6c0b4a0fed	\N	в работе	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
6	ee00ad97-1585-499d-873d-846a736a4ea1	\N	в работе	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
7	01e48fc6-76ea-415c-b2b1-3acb2798ebbd	\N	в простое	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
8	b17245ed-0cc1-48c5-8167-77322e8288cb	\N	в работе	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
9	599721ed-bd9c-4827-8c87-77a4080ee814	\N	в работе	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
10	7d1c2c0d-4ad8-4410-9b0c-4c70703f24f4	\N	в работе	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
11	e8e87e8b-97ee-4086-9cf3-0b6b7ce824a9	\N	в работе	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
12	1de031d7-6110-4d80-86a0-cdfbfbc099d0	\N	в ремонте	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
13	41b515c3-a718-4c1c-8bd7-7f1a050a6ca2	\N	в работе	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
14	f01e5edf-3df1-4820-bfa7-8ff0ba9bfc23	\N	в работе	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
15	ed08ff64-31e4-4abe-9d63-12c8676ad902	\N	в работе	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	\N	\N
16	751480e0-6adc-4484-b15c-3d6c0b4a0fed	в работе	в ремонте	2026-12-15 20:34:29.411346+05	433c917e-f480-4093-bd5b-d10a62650810	ac62ba97-0096-424f-9dec-f11fffcc6a57	Заявка Z-2026-0001 переведена в статус «в работе»
17	751480e0-6adc-4484-b15c-3d6c0b4a0fed	в ремонте	в работе	2026-12-15 20:34:29.411346+05	433c917e-f480-4093-bd5b-d10a62650810	ac62ba97-0096-424f-9dec-f11fffcc6a57	Заявка Z-2026-0001 переведена в статус «закрыта»; других активных заявок по оборудованию нет
18	751480e0-6adc-4484-b15c-3d6c0b4a0fed	в работе	в ремонте	2026-12-15 20:34:29.411346+05	\N	48dc5983-de9e-4d82-a886-a765b28b130a	Заявка Z-2026-0002 переведена в статус «в работе»
19	751480e0-6adc-4484-b15c-3d6c0b4a0fed	в ремонте	в работе	2026-12-15 20:34:29.411346+05	433c917e-f480-4093-bd5b-d10a62650810	48dc5983-de9e-4d82-a886-a765b28b130a	Заявка Z-2026-0002 переведена в статус «закрыта»; других активных заявок по оборудованию нет
20	751480e0-6adc-4484-b15c-3d6c0b4a0fed	в работе	в ремонте	2026-12-16 14:30:01.854806+05	433c917e-f480-4093-bd5b-d10a62650810	943c19c4-cdaa-42b1-b39c-a6778c748919	Заявка Z-2026-0003 переведена в статус «в работе»
21	751480e0-6adc-4484-b15c-3d6c0b4a0fed	в ремонте	в работе	2026-12-16 14:33:36.595372+05	433c917e-f480-4093-bd5b-d10a62650810	943c19c4-cdaa-42b1-b39c-a6778c748919	Заявка Z-2026-0003 переведена в статус «закрыта»; других активных заявок по оборудованию нет
22	751480e0-6adc-4484-b15c-3d6c0b4a0fed	в работе	в ремонте	2026-12-16 14:38:14.54652+05	433c917e-f480-4093-bd5b-d10a62650810	fc9d3c47-154b-4f62-9ade-1c60e4b08271	Заявка Z-2026-0004 переведена в статус «в работе»
\.


--
-- Data for Name: maintenance_schedule; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.maintenance_schedule (id, equipment_id, maintenance_type_id, planned_date, status, brigade_id, notes, created_by, created_at, updated_at, completed_at) FROM stdin;
397a44e4-8d19-4aaa-9680-6885b84cb821	751480e0-6adc-4484-b15c-3d6c0b4a0fed	46a51c94-e9f3-47f2-a6a3-711759e646c3	2027-12-15	назначено	19d882fc-78a0-4487-9332-19dbda8e0989	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
1dc5d0e0-7c8d-4a5c-8eed-9b606419ac78	751480e0-6adc-4484-b15c-3d6c0b4a0fed	115c3815-90e0-4f7e-af23-9d3cd2df4307	2027-05-10	назначено	19d882fc-78a0-4487-9332-19dbda8e0989	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
23a2b82a-2083-40af-a7ac-7c989594bfa0	e24d9afe-40e3-48a9-a57f-b5ef5c6588c2	e8b8cc2b-0b72-4111-8534-db0197dff47d	2027-04-05	назначено	19d882fc-78a0-4487-9332-19dbda8e0989	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
1612454b-3dcf-48aa-bfd7-ee5a032d5752	cb22c821-75e4-4c44-9329-148c04873d23	e8b8cc2b-0b72-4111-8534-db0197dff47d	2027-07-10	назначено	19d882fc-78a0-4487-9332-19dbda8e0989	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
e4c0e21a-61d8-461e-8bd1-ac57e72c2658	751480e0-6adc-4484-b15c-3d6c0b4a0fed	e8b8cc2b-0b72-4111-8534-db0197dff47d	2027-01-20	назначено	19d882fc-78a0-4487-9332-19dbda8e0989	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
171c145d-769e-450c-b7b0-c99e7bff717b	cb22c821-75e4-4c44-9329-148c04873d23	b7e590aa-0618-4b9a-aea8-44829db8c1c9	2027-01-25	назначено	19d882fc-78a0-4487-9332-19dbda8e0989	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
79e330c3-954c-4e31-b240-7a87a149fc88	751480e0-6adc-4484-b15c-3d6c0b4a0fed	b7e590aa-0618-4b9a-aea8-44829db8c1c9	2027-09-10	назначено	19d882fc-78a0-4487-9332-19dbda8e0989	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
473c68f9-0768-4f6b-87c2-f5b4b3c83396	751480e0-6adc-4484-b15c-3d6c0b4a0fed	b7e590aa-0618-4b9a-aea8-44829db8c1c9	2027-03-10	назначено	19d882fc-78a0-4487-9332-19dbda8e0989	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
b377e811-18e8-46e0-8b43-9e9958ccd8f2	b17245ed-0cc1-48c5-8167-77322e8288cb	115c3815-90e0-4f7e-af23-9d3cd2df4307	2027-10-05	назначено	3871239c-ab65-4343-a9b1-049a401e138b	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
b2502c09-87db-4531-9e25-40497a915ee2	b17245ed-0cc1-48c5-8167-77322e8288cb	e8b8cc2b-0b72-4111-8534-db0197dff47d	2027-02-15	назначено	3871239c-ab65-4343-a9b1-049a401e138b	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
fc6c5b79-997d-47bf-b87d-48185effdf9d	7d1c2c0d-4ad8-4410-9b0c-4c70703f24f4	e8b8cc2b-0b72-4111-8534-db0197dff47d	2027-08-15	назначено	3871239c-ab65-4343-a9b1-049a401e138b	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
a2ed5885-de77-4e65-a26c-e7ee8d034b15	ee00ad97-1585-499d-873d-846a736a4ea1	b7e590aa-0618-4b9a-aea8-44829db8c1c9	2027-04-15	назначено	3871239c-ab65-4343-a9b1-049a401e138b	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
37e0db2c-f054-4101-ad45-9ba6ab9ff591	b17245ed-0cc1-48c5-8167-77322e8288cb	b7e590aa-0618-4b9a-aea8-44829db8c1c9	2027-05-20	назначено	3871239c-ab65-4343-a9b1-049a401e138b	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
16bc26b3-32c7-43f2-80c8-c1a1a7882d71	7d1c2c0d-4ad8-4410-9b0c-4c70703f24f4	b7e590aa-0618-4b9a-aea8-44829db8c1c9	2027-02-05	назначено	3871239c-ab65-4343-a9b1-049a401e138b	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
af06df44-80f1-4219-b969-084e59189472	ed08ff64-31e4-4abe-9d63-12c8676ad902	115c3815-90e0-4f7e-af23-9d3cd2df4307	2027-11-10	назначено	d767579d-6fb9-460e-b10b-4404e845622d	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
833b8624-6384-47a9-b47d-924d8e4133be	41b515c3-a718-4c1c-8bd7-7f1a050a6ca2	e8b8cc2b-0b72-4111-8534-db0197dff47d	2027-03-25	назначено	d767579d-6fb9-460e-b10b-4404e845622d	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
d939a716-744a-4ce5-86c0-44e718cdba6a	ed08ff64-31e4-4abe-9d63-12c8676ad902	e8b8cc2b-0b72-4111-8534-db0197dff47d	2027-06-05	назначено	d767579d-6fb9-460e-b10b-4404e845622d	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
95cc059a-2601-4997-ab70-b39433b198b2	ed08ff64-31e4-4abe-9d63-12c8676ad902	b7e590aa-0618-4b9a-aea8-44829db8c1c9	2027-03-20	назначено	d767579d-6fb9-460e-b10b-4404e845622d	Плановое ТО по графику на 2027 год (Приложение 6)	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05	\N
\.


--
-- Data for Name: maintenance_types; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.maintenance_types (id, code, name, description, periodicity_value, periodicity_unit, planned_duration_hours, requires_shutdown, is_active, created_at, updated_at) FROM stdin;
b7e590aa-0618-4b9a-aea8-44829db8c1c9	TO-1	Ежемесячное ТО	Визуальный осмотр, проверка креплений, смазка, контроль температуры и вибрации, замена расходных материалов (фильтры, масло).	30	дни	4.00	f	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
e8b8cc2b-0b72-4111-8534-db0197dff47d	TO-2	Квартальное ТО	Углублённая диагностика, замеры зазоров, проверка электрооборудования, замена быстроизнашивающихся деталей.	90	дни	8.00	f	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
115c3815-90e0-4f7e-af23-9d3cd2df4307	TO-3	Полугодовое ТО	Полное ТО с частичной разборкой, дефектовка узлов, ремонт мелких неисправностей, калибровка.	180	дни	16.00	t	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
46a51c94-e9f3-47f2-a6a3-711759e646c3	TO-4	Годовое ТО	Капитальное ТО с полной разборкой, заменой изношенных деталей, обновлением ПО (для станков с ЧПУ), испытаниями.	365	дни	32.00	t	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
bb8f93af-b58a-4c30-8792-951d7fe813b1	TP	Текущий ремонт	Устранение внезапных отказов, замена вышедших из строя узлов и деталей, восстановление работоспособности.	\N	\N	12.00	t	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
02330e07-64c9-4e90-bd31-37512b0c6da2	KR	Капитальный ремонт	Полное восстановление ресурса оборудования с заменой базовых деталей, модернизация, продление срока службы.	\N	\N	120.00	t	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
\.


--
-- Data for Name: materials; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.materials (id, code, name, unit, stock_quantity, min_stock, storage_location, price, supplier, is_active, created_at, updated_at) FROM stdin;
4aeda257-d834-480d-8a35-e0363612adf0	М-002	Смазка Литол-24	кг	80.000	20.000	Склад №3	450.00	ООО «ПромСнаб»	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
d3319295-b15c-41d0-b68c-8db6e25023c3	М-006	Электрод сварочный МР-3	кг	300.000	100.000	Склад №4	210.00	ООО «СварТех»	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
e39cabc1-b98c-472a-a741-28c7df2eeffe	М-007	Провод ПВС 3х2,5	м	500.000	100.000	Склад №2	85.00	ООО «ЭлектроСнаб»	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
47553a95-d47d-42d9-bc46-cb41ab561407	М-008	Термопара ТХК	шт	20.000	5.000	Склад №2	1250.00	ООО «ТеплоПрибор»	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
357e84e7-12e6-4a4d-aaf5-d817b0a68a5a	М-009	Масло трансформаторное	л	150.000	50.000	Склад №3	290.00	ООО «ПромСнаб»	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
58ca93de-44d9-4de9-a1f5-8f61c607cc70	М-010	Изолента ПВХ	рул	30.000	10.000	Склад №2	60.00	ООО «ЭлектроСнаб»	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
a8bf6aa4-a075-446f-aa63-f7ca1479de70	М-001	Масло индустриальное И-20	л	190.000	50.000	Склад №3	380.00	ООО «ПромСнаб»	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
5a0a168f-784d-4652-abac-e4efa974bbfc	М-003	Фильтр масляный (16К20)	шт	14.000	5.000	Склад №1	650.00	ООО «ТехноКомплект»	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
a54184a6-d727-46be-b9ad-b5a0b07d54bf	М-005	Подшипник 6-205	шт	46.000	15.000	Склад №2	420.00	ООО «ПромСнаб»	t	2026-12-15 20:34:29.411346+05	2026-12-16 14:31:54.066488+05
4d9a812f-9ba8-46a8-9975-ef9df3b38c89	М-004	Ремень приводной (6Р13Ф3)	шт	2.000	3.000	Склад №1	890.00	ООО «ТехноКомплект»	t	2026-12-15 20:34:29.411346+05	2026-12-16 14:38:40.474327+05
\.


--
-- Data for Name: refresh_tokens; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.refresh_tokens (id, user_id, token_hash, expires_at, revoked_at, created_at) FROM stdin;
\.


--
-- Data for Name: report_links; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.report_links (id, token, report_type, params, created_by, expires_at, created_at) FROM stdin;
\.


--
-- Data for Name: users; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.users (id, email, phone, last_name, first_name, middle_name, password_hash, role, workshop_id, is_active, registered_at, updated_at) FROM stdin;
433c917e-f480-4093-bd5b-d10a62650810	master1@toir-prof.ru	+7 (495) 555-01-04	Иванов	Иван	Иванович	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	master	db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
93269376-2321-490d-9701-e6b6eaf23763	master2@toir-prof.ru	+7 (495) 555-01-05	Петров	Пётр	Петрович	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	master	47e26571-ccc2-4a7d-9403-fe6b43ae4714	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
760829ce-77ec-4fd2-8852-27548250e4d1	master3@toir-prof.ru	+7 (495) 555-01-06	Сидоров	Сергей	Сергеевич	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	master	c84bb3c2-0b97-4442-b759-ad4c57a1f42c	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
31ec1ac4-c760-4685-807d-0083494f96f7	worker10@toir-prof.ru	+7 (495) 555-01-19	Крылов	Олег	Николаевич	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
a6028627-3ede-4e1e-bc0b-1a5481d84414	worker9@toir-prof.ru	+7 (495) 555-01-18	Павлов	Денис	Андреевич	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
33f18152-cfb1-43b3-8ef1-9cb2252f3002	worker8@toir-prof.ru	+7 (495) 555-01-17	Егоров	Илья	Владимирович	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
48de8fb6-ca53-4e2d-905d-e33d5f1e544b	worker7@toir-prof.ru	+7 (495) 555-01-16	Фёдоров	Антон	Сергеевич	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
4138a924-037c-4823-86a5-3cd4a321c0ec	worker6@toir-prof.ru	+7 (495) 555-01-15	Новиков	Егор	Дмитриевич	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
c63b15c2-20da-47f7-826d-9f958a3d7a8c	worker5@toir-prof.ru	+7 (495) 555-01-14	Козлов	Роман	Алексеевич	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
e81d0b4e-c9f2-454b-afeb-4787a607f334	worker4@toir-prof.ru	+7 (495) 555-01-13	Лебедев	Максим	Олегович	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
bd73d20c-66dd-4e60-a183-0377e4a6b042	worker3@toir-prof.ru	+7 (495) 555-01-12	Попов	Владимир	Игоревич	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
eed0e1fe-6389-4315-beba-0245ed7cb303	worker2@toir-prof.ru	+7 (495) 555-01-11	Смирнов	Николай	Павлович	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
e374e5d1-8b41-46be-b883-a0e8a8d75bcd	worker1@toir-prof.ru	+7 (495) 555-01-10	Кузнецов	Андрей	Сергеевич	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
01713361-2fa6-4c79-831e-c72b7e7cd2b5	brig3@toir-prof.ru	+7 (495) 555-01-09	Волков	Евгений	Евгеньевич	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
13dc68ff-7d81-400e-96b2-662886c628a6	brig2@toir-prof.ru	+7 (495) 555-01-08	Морозов	Дмитрий	Дмитриевич	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
f84ba0f9-9c34-441e-8c5d-4945e67b03c6	brig1@toir-prof.ru	+7 (495) 555-01-07	Соколов	Алексей	Андреевич	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	brigade_member	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	engineer@toir-prof.ru	+7 (495) 555-01-03	Белов	Иван	Андреевич	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	engineer	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
ac5177d9-0a43-4e55-b750-9db37c7c731a	manager@toir-prof.ru	+7 (495) 555-01-02	Громов	Виктор	Владимирович	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	manager	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
63c3793f-26d7-4103-bbdb-4f50c1e0b6d5	admin@toir-prof.ru	+7 (495) 555-01-01	Администратор	Александр	Александрович	PBKDF2$100000$Wk8vnTwbfmqPDSxLao4PHQ==$6RaFGheQ45Ze8QwT5WtJ9YnSU0ds2ExkMV0FeoDMhCc=	admin	\N	t	2026-12-15 20:34:29.411346+05	2026-12-15 20:34:29.411346+05
\.


--
-- Data for Name: work_order_materials; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.work_order_materials (id, work_order_id, material_id, quantity, unit_price, written_off_at, written_off_by) FROM stdin;
54951076-3869-4908-b7b3-4d9e54b0224c	ac62ba97-0096-424f-9dec-f11fffcc6a57	a8bf6aa4-a075-446f-aa63-f7ca1479de70	10.000	380.00	2026-10-20 13:30:00+05	433c917e-f480-4093-bd5b-d10a62650810
e87a2d6d-bb67-48fd-b25f-05c03f78a5ed	ac62ba97-0096-424f-9dec-f11fffcc6a57	5a0a168f-784d-4652-abac-e4efa974bbfc	1.000	650.00	2026-10-20 13:30:00+05	433c917e-f480-4093-bd5b-d10a62650810
cf8e3689-ac07-4d25-883e-585ee09d07d1	48dc5983-de9e-4d82-a886-a765b28b130a	4d9a812f-9ba8-46a8-9975-ef9df3b38c89	1.000	890.00	2026-11-12 12:00:00+05	\N
36169431-00d6-4578-8096-25368ad9911b	48dc5983-de9e-4d82-a886-a765b28b130a	a54184a6-d727-46be-b9ad-b5a0b07d54bf	2.000	420.00	2026-11-12 12:00:00+05	\N
8c6679d6-2bbb-4f68-9c09-5d8ac6b94bbf	943c19c4-cdaa-42b1-b39c-a6778c748919	4d9a812f-9ba8-46a8-9975-ef9df3b38c89	1.000	890.00	2026-12-16 14:31:54.066488+05	433c917e-f480-4093-bd5b-d10a62650810
a42931e3-cf7f-4659-a19d-2429ca5d271d	943c19c4-cdaa-42b1-b39c-a6778c748919	a54184a6-d727-46be-b9ad-b5a0b07d54bf	2.000	420.00	2026-12-16 14:31:54.066488+05	433c917e-f480-4093-bd5b-d10a62650810
52c2c0f0-f913-4595-8a8a-1dfcaadc30f0	fc9d3c47-154b-4f62-9ade-1c60e4b08271	4d9a812f-9ba8-46a8-9975-ef9df3b38c89	6.000	890.00	2026-12-16 14:38:40.474327+05	433c917e-f480-4093-bd5b-d10a62650810
\.


--
-- Data for Name: work_order_status_history; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.work_order_status_history (id, work_order_id, old_status, new_status, changed_at, changed_by, comment) FROM stdin;
1	ac62ba97-0096-424f-9dec-f11fffcc6a57	\N	создана	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	Заявка создана инженером по плану ТО-2
2	ac62ba97-0096-424f-9dec-f11fffcc6a57	создана	назначена	2026-12-15 20:34:29.411346+05	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	Назначена бригада №1, мастер — Иванов И.И.
3	ac62ba97-0096-424f-9dec-f11fffcc6a57	назначена	в работе	2026-12-15 20:34:29.411346+05	433c917e-f480-4093-bd5b-d10a62650810	Работы начаты бригадой №1
4	ac62ba97-0096-424f-9dec-f11fffcc6a57	в работе	выполнена	2026-12-15 20:34:29.411346+05	433c917e-f480-4093-bd5b-d10a62650810	Работы завершены, отчёт приложен
5	ac62ba97-0096-424f-9dec-f11fffcc6a57	выполнена	закрыта	2026-12-15 20:34:29.411346+05	433c917e-f480-4093-bd5b-d10a62650810	Принято мастером, заявка закрыта
6	48dc5983-de9e-4d82-a886-a765b28b130a	\N	создана	2026-12-15 20:34:29.411346+05	433c917e-f480-4093-bd5b-d10a62650810	Аварийная заявка создана мастером цеха
7	48dc5983-de9e-4d82-a886-a765b28b130a	создана	назначена	2026-12-15 20:34:29.411346+05	433c917e-f480-4093-bd5b-d10a62650810	Назначена бригада №1 (бригадир Соколов А.А.)
8	48dc5983-de9e-4d82-a886-a765b28b130a	назначена	в работе	2026-12-15 20:34:29.411346+05	\N	Бригада приступила к работам
9	48dc5983-de9e-4d82-a886-a765b28b130a	в работе	выполнена	2026-12-15 20:34:29.411346+05	\N	Ремонт завершён, станок исправен
10	48dc5983-de9e-4d82-a886-a765b28b130a	выполнена	закрыта	2026-12-15 20:34:29.411346+05	433c917e-f480-4093-bd5b-d10a62650810	Принято мастером, заявка закрыта
11	943c19c4-cdaa-42b1-b39c-a6778c748919	\N	создана	2026-12-16 14:28:18.656755+05	433c917e-f480-4093-bd5b-d10a62650810	Создание заявки
12	943c19c4-cdaa-42b1-b39c-a6778c748919	создана	назначена	2026-12-16 14:29:53.78768+05	433c917e-f480-4093-bd5b-d10a62650810	Назначена бригада: B1 — Бригада №1 (механики-ремонтники) [Цех №1 — Механосборочный]
13	943c19c4-cdaa-42b1-b39c-a6778c748919	назначена	в работе	2026-12-16 14:30:01.854806+05	433c917e-f480-4093-bd5b-d10a62650810	Работы начаты
14	943c19c4-cdaa-42b1-b39c-a6778c748919	в работе	выполнена	2026-12-16 14:31:54.066488+05	433c917e-f480-4093-bd5b-d10a62650810	Работы выполнены
15	943c19c4-cdaa-42b1-b39c-a6778c748919	выполнена	закрыта	2026-12-16 14:33:36.595372+05	433c917e-f480-4093-bd5b-d10a62650810	Заявка проверена и закрыта мастером
16	fc9d3c47-154b-4f62-9ade-1c60e4b08271	\N	создана	2026-12-16 14:37:58.569662+05	433c917e-f480-4093-bd5b-d10a62650810	Создание заявки
17	fc9d3c47-154b-4f62-9ade-1c60e4b08271	создана	назначена	2026-12-16 14:38:11.435908+05	433c917e-f480-4093-bd5b-d10a62650810	Назначена бригада: B2 — Бригада №2 (электрики-сварщики) [Цех №2 — Сварочно-термический]
18	fc9d3c47-154b-4f62-9ade-1c60e4b08271	назначена	в работе	2026-12-16 14:38:14.54652+05	433c917e-f480-4093-bd5b-d10a62650810	Работы начаты
19	fc9d3c47-154b-4f62-9ade-1c60e4b08271	в работе	выполнена	2026-12-16 14:38:40.474327+05	433c917e-f480-4093-bd5b-d10a62650810	Работы выполнены
\.


--
-- Data for Name: work_orders; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.work_orders (id, number, order_type, priority, status, equipment_id, maintenance_type_id, schedule_id, description, reason, created_by, master_id, brigade_id, planned_start_at, planned_end_at, actual_start_at, actual_end_at, report, cancellation_reason, created_at, updated_at) FROM stdin;
ac62ba97-0096-424f-9dec-f11fffcc6a57	Z-2026-0001	плановая	средний	закрыта	751480e0-6adc-4484-b15c-3d6c0b4a0fed	e8b8cc2b-0b72-4111-8534-db0197dff47d	\N	Плановое ТО-2 токарно-винторезного станка 16К20 (демо-заявка за 2026 год)	\N	91f0d4ce-3f92-4bf9-be2e-b3e48f63be6d	433c917e-f480-4093-bd5b-d10a62650810	19d882fc-78a0-4487-9332-19dbda8e0989	2026-10-20 08:00:00+05	2026-10-20 16:00:00+05	2026-10-20 08:00:00+05	2026-10-20 16:00:00+05	Плановое ТО-2 выполнено в полном объёме: проведены углублённая диагностика, замеры зазоров, проверка электрооборудования, замена масла и масляного фильтра. Замечаний нет.	\N	2026-10-19 09:00:00+05	2026-10-20 16:30:00+05
48dc5983-de9e-4d82-a886-a765b28b130a	Z-2026-0002	аварийная	высокий	закрыта	751480e0-6adc-4484-b15c-3d6c0b4a0fed	\N	\N	При работе станка 16К20 оборвался ремень привода, заклинило шпиндель. Требуется замена ремня и ревизия шпинделя	Износ ремня привода, превышение срока эксплуатации	433c917e-f480-4093-bd5b-d10a62650810	433c917e-f480-4093-bd5b-d10a62650810	19d882fc-78a0-4487-9332-19dbda8e0989	2026-11-12 09:00:00+05	2026-11-12 15:00:00+05	2026-11-12 09:00:00+05	2026-11-12 13:00:00+05	Заменён ремень привода, выполнена ревизия шпинделя, заменены подшипники 6-205 (2 шт.). Станок проверен под нагрузкой, замечаний нет.	\N	2026-11-12 08:30:00+05	2026-11-12 13:30:00+05
943c19c4-cdaa-42b1-b39c-a6778c748919	Z-2026-0003	аварийная	высокий	закрыта	751480e0-6adc-4484-b15c-3d6c0b4a0fed	\N	\N	Обрыв приводного ремня, ревизия шпинделя	Износ ремня привода	433c917e-f480-4093-bd5b-d10a62650810	433c917e-f480-4093-bd5b-d10a62650810	19d882fc-78a0-4487-9332-19dbda8e0989	2026-12-16 14:37:00+05	2026-12-16 18:37:00+05	2026-12-16 14:30:01.862599+05	2026-12-16 14:31:54.416123+05	Заменён приводной ремень и подшипник шпинделя, проведена проверка	\N	2026-12-16 14:28:18.656755+05	2026-12-16 14:33:36.595372+05
fc9d3c47-154b-4f62-9ade-1c60e4b08271	Z-2026-0004	аварийная	высокий	выполнена	751480e0-6adc-4484-b15c-3d6c0b4a0fed	\N	\N	Тест остатков	Тест	433c917e-f480-4093-bd5b-d10a62650810	433c917e-f480-4093-bd5b-d10a62650810	3871239c-ab65-4343-a9b1-049a401e138b	2026-12-16 14:47:00+05	2026-12-16 18:47:00+05	2026-12-16 14:38:14.558814+05	2026-12-16 14:38:40.587521+05	Работа выполнена в полном объеме	\N	2026-12-16 14:37:58.569662+05	2026-12-16 14:38:40.474327+05
\.


--
-- Data for Name: workshops; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.workshops (id, code, name, description, created_at) FROM stdin;
db1427a3-4ed1-47cf-a0f4-1e8a36cdd8b7	C1	Цех №1 — Механосборочный	Изготовление и сборка корпусных деталей, механическая обработка заготовок.	2026-12-15 20:34:29.411346+05
47e26571-ccc2-4a7d-9403-fe6b43ae4714	C2	Цех №2 — Сварочно-термический	Сварочные работы, термическая обработка деталей, нанесение защитных покрытий.	2026-12-15 20:34:29.411346+05
c84bb3c2-0b97-4442-b759-ad4c57a1f42c	C3	Цех №3 — Электротехнический	Ремонт и обслуживание электрооборудования, наладка систем управления, КИПиА.	2026-12-15 20:34:29.411346+05
\.


--
-- Name: audit_log_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.audit_log_id_seq', 111, true);


--
-- Name: equipment_status_history_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.equipment_status_history_id_seq', 22, true);


--
-- Name: work_order_number_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.work_order_number_seq', 4, true);


--
-- Name: work_order_status_history_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.work_order_status_history_id_seq', 19, true);


--
-- Name: audit_log audit_log_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_log
    ADD CONSTRAINT audit_log_pkey PRIMARY KEY (id);


--
-- Name: brigades brigades_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.brigades
    ADD CONSTRAINT brigades_pkey PRIMARY KEY (id);


--
-- Name: equipment equipment_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.equipment
    ADD CONSTRAINT equipment_pkey PRIMARY KEY (id);


--
-- Name: equipment_status_history equipment_status_history_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.equipment_status_history
    ADD CONSTRAINT equipment_status_history_pkey PRIMARY KEY (id);


--
-- Name: maintenance_schedule maintenance_schedule_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.maintenance_schedule
    ADD CONSTRAINT maintenance_schedule_pkey PRIMARY KEY (id);


--
-- Name: maintenance_types maintenance_types_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.maintenance_types
    ADD CONSTRAINT maintenance_types_pkey PRIMARY KEY (id);


--
-- Name: materials materials_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.materials
    ADD CONSTRAINT materials_pkey PRIMARY KEY (id);


--
-- Name: brigade_members pk_brigade_members; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.brigade_members
    ADD CONSTRAINT pk_brigade_members PRIMARY KEY (brigade_id, user_id);


--
-- Name: refresh_tokens refresh_tokens_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.refresh_tokens
    ADD CONSTRAINT refresh_tokens_pkey PRIMARY KEY (id);


--
-- Name: report_links report_links_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.report_links
    ADD CONSTRAINT report_links_pkey PRIMARY KEY (id);


--
-- Name: brigade_members uq_brigade_members_user; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.brigade_members
    ADD CONSTRAINT uq_brigade_members_user UNIQUE (user_id);


--
-- Name: brigades uq_brigades_code; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.brigades
    ADD CONSTRAINT uq_brigades_code UNIQUE (code);


--
-- Name: brigades uq_brigades_name; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.brigades
    ADD CONSTRAINT uq_brigades_name UNIQUE (name);


--
-- Name: equipment uq_equipment_inventory_number; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.equipment
    ADD CONSTRAINT uq_equipment_inventory_number UNIQUE (inventory_number);


--
-- Name: maintenance_types uq_maintenance_types_code; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.maintenance_types
    ADD CONSTRAINT uq_maintenance_types_code UNIQUE (code);


--
-- Name: materials uq_materials_code; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.materials
    ADD CONSTRAINT uq_materials_code UNIQUE (code);


--
-- Name: refresh_tokens uq_refresh_tokens_hash; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.refresh_tokens
    ADD CONSTRAINT uq_refresh_tokens_hash UNIQUE (token_hash);


--
-- Name: report_links uq_report_links_token; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.report_links
    ADD CONSTRAINT uq_report_links_token UNIQUE (token);


--
-- Name: maintenance_schedule uq_schedule_equipment_type_date; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.maintenance_schedule
    ADD CONSTRAINT uq_schedule_equipment_type_date UNIQUE (equipment_id, maintenance_type_id, planned_date);


--
-- Name: users uq_users_email; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT uq_users_email UNIQUE (email);


--
-- Name: users uq_users_phone; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT uq_users_phone UNIQUE (phone);


--
-- Name: work_orders uq_work_orders_number; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_orders
    ADD CONSTRAINT uq_work_orders_number UNIQUE (number);


--
-- Name: work_orders uq_work_orders_schedule; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_orders
    ADD CONSTRAINT uq_work_orders_schedule UNIQUE (schedule_id);


--
-- Name: workshops uq_workshops_code; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.workshops
    ADD CONSTRAINT uq_workshops_code UNIQUE (code);


--
-- Name: workshops uq_workshops_name; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.workshops
    ADD CONSTRAINT uq_workshops_name UNIQUE (name);


--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);


--
-- Name: work_order_materials work_order_materials_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_order_materials
    ADD CONSTRAINT work_order_materials_pkey PRIMARY KEY (id);


--
-- Name: work_order_status_history work_order_status_history_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_order_status_history
    ADD CONSTRAINT work_order_status_history_pkey PRIMARY KEY (id);


--
-- Name: work_orders work_orders_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_orders
    ADD CONSTRAINT work_orders_pkey PRIMARY KEY (id);


--
-- Name: workshops workshops_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.workshops
    ADD CONSTRAINT workshops_pkey PRIMARY KEY (id);


--
-- Name: idx_audit_action; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_audit_action ON public.audit_log USING btree (action);


--
-- Name: idx_audit_entity; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_audit_entity ON public.audit_log USING btree (entity_type, entity_id);


--
-- Name: idx_audit_occurred_at; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_audit_occurred_at ON public.audit_log USING btree (occurred_at DESC);


--
-- Name: idx_audit_user; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_audit_user ON public.audit_log USING btree (user_id);


--
-- Name: idx_brigade_members_user; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_brigade_members_user ON public.brigade_members USING btree (user_id);


--
-- Name: idx_brigades_workshop; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_brigades_workshop ON public.brigades USING btree (workshop_id);


--
-- Name: idx_equipment_history_changed_by; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_equipment_history_changed_by ON public.equipment_status_history USING btree (changed_by);


--
-- Name: idx_equipment_history_equipment; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_equipment_history_equipment ON public.equipment_status_history USING btree (equipment_id, changed_at DESC);


--
-- Name: idx_equipment_history_work_order; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_equipment_history_work_order ON public.equipment_status_history USING btree (work_order_id);


--
-- Name: idx_equipment_name; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_equipment_name ON public.equipment USING btree (name);


--
-- Name: idx_equipment_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_equipment_status ON public.equipment USING btree (status);


--
-- Name: idx_equipment_workshop; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_equipment_workshop ON public.equipment USING btree (workshop_id);


--
-- Name: idx_materials_active; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_materials_active ON public.materials USING btree (is_active);


--
-- Name: idx_materials_name; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_materials_name ON public.materials USING btree (name);


--
-- Name: idx_refresh_tokens_expires_at; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_refresh_tokens_expires_at ON public.refresh_tokens USING btree (expires_at);


--
-- Name: idx_refresh_tokens_user; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_refresh_tokens_user ON public.refresh_tokens USING btree (user_id);


--
-- Name: idx_report_links_created_by; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_report_links_created_by ON public.report_links USING btree (created_by);


--
-- Name: idx_report_links_expires_at; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_report_links_expires_at ON public.report_links USING btree (expires_at);


--
-- Name: idx_schedule_brigade; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_schedule_brigade ON public.maintenance_schedule USING btree (brigade_id);


--
-- Name: idx_schedule_equipment; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_schedule_equipment ON public.maintenance_schedule USING btree (equipment_id);


--
-- Name: idx_schedule_planned_date; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_schedule_planned_date ON public.maintenance_schedule USING btree (planned_date);


--
-- Name: idx_schedule_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_schedule_status ON public.maintenance_schedule USING btree (status);


--
-- Name: idx_schedule_status_date; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_schedule_status_date ON public.maintenance_schedule USING btree (status, planned_date);


--
-- Name: idx_schedule_type; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_schedule_type ON public.maintenance_schedule USING btree (maintenance_type_id);


--
-- Name: idx_users_is_active; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_users_is_active ON public.users USING btree (is_active);


--
-- Name: idx_users_role; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_users_role ON public.users USING btree (role);


--
-- Name: idx_users_workshop; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_users_workshop ON public.users USING btree (workshop_id);


--
-- Name: idx_wo_history_changed_by; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_wo_history_changed_by ON public.work_order_status_history USING btree (changed_by);


--
-- Name: idx_wo_history_work_order; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_wo_history_work_order ON public.work_order_status_history USING btree (work_order_id, changed_at);


--
-- Name: idx_wom_material; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_wom_material ON public.work_order_materials USING btree (material_id);


--
-- Name: idx_wom_work_order; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_wom_work_order ON public.work_order_materials USING btree (work_order_id);


--
-- Name: idx_wom_written_off_at; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_wom_written_off_at ON public.work_order_materials USING btree (written_off_at);


--
-- Name: idx_wom_written_off_by; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_wom_written_off_by ON public.work_order_materials USING btree (written_off_by);


--
-- Name: idx_work_orders_actual_start; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_work_orders_actual_start ON public.work_orders USING btree (actual_start_at);


--
-- Name: idx_work_orders_brigade; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_work_orders_brigade ON public.work_orders USING btree (brigade_id);


--
-- Name: idx_work_orders_created_at; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_work_orders_created_at ON public.work_orders USING btree (created_at);


--
-- Name: idx_work_orders_created_by; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_work_orders_created_by ON public.work_orders USING btree (created_by);


--
-- Name: idx_work_orders_equipment; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_work_orders_equipment ON public.work_orders USING btree (equipment_id);


--
-- Name: idx_work_orders_master; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_work_orders_master ON public.work_orders USING btree (master_id);


--
-- Name: idx_work_orders_planned_end; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_work_orders_planned_end ON public.work_orders USING btree (planned_end_at);


--
-- Name: idx_work_orders_priority; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_work_orders_priority ON public.work_orders USING btree (priority);


--
-- Name: idx_work_orders_status; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_work_orders_status ON public.work_orders USING btree (status);


--
-- Name: idx_work_orders_type; Type: INDEX; Schema: public; Owner: postgres
--

CREATE INDEX idx_work_orders_type ON public.work_orders USING btree (order_type);


--
-- Name: brigades trg_audit_brigades; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_brigades AFTER INSERT OR DELETE OR UPDATE ON public.brigades FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row('brigade');


--
-- Name: equipment trg_audit_equipment; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_equipment AFTER INSERT OR DELETE OR UPDATE ON public.equipment FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row('equipment');


--
-- Name: maintenance_schedule trg_audit_maintenance_schedule; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_maintenance_schedule AFTER INSERT OR DELETE OR UPDATE ON public.maintenance_schedule FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row('maintenance_schedule');


--
-- Name: maintenance_types trg_audit_maintenance_types; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_maintenance_types AFTER INSERT OR DELETE OR UPDATE ON public.maintenance_types FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row('maintenance_type');


--
-- Name: materials trg_audit_materials; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_materials AFTER INSERT OR DELETE OR UPDATE ON public.materials FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row('material');


--
-- Name: users trg_audit_users; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_users AFTER INSERT OR DELETE OR UPDATE ON public.users FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row('user');


--
-- Name: work_order_materials trg_audit_work_order_materials; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_work_order_materials AFTER INSERT OR DELETE OR UPDATE ON public.work_order_materials FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row('work_order_material');


--
-- Name: work_orders trg_audit_work_orders; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_audit_work_orders AFTER INSERT OR DELETE OR UPDATE ON public.work_orders FOR EACH ROW EXECUTE FUNCTION public.fn_audit_row('work_order');


--
-- Name: brigade_members trg_brigade_member_role; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_brigade_member_role BEFORE INSERT OR UPDATE ON public.brigade_members FOR EACH ROW EXECUTE FUNCTION public.fn_brigade_member_role_trg();


--
-- Name: brigades trg_brigades_touch; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_brigades_touch BEFORE UPDATE ON public.brigades FOR EACH ROW EXECUTE FUNCTION public.fn_touch_updated_at();


--
-- Name: equipment trg_equipment_dates; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_equipment_dates BEFORE INSERT OR UPDATE ON public.equipment FOR EACH ROW EXECUTE FUNCTION public.fn_equipment_dates_trg();


--
-- Name: equipment trg_equipment_status_guard; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_equipment_status_guard BEFORE UPDATE OF status ON public.equipment FOR EACH ROW EXECUTE FUNCTION public.fn_equipment_status_guard_trg();


--
-- Name: equipment trg_equipment_status_history; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_equipment_status_history AFTER INSERT OR UPDATE OF status ON public.equipment FOR EACH ROW EXECUTE FUNCTION public.fn_equipment_status_history_trg();


--
-- Name: maintenance_schedule trg_maintenance_schedule_delete_guard; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_maintenance_schedule_delete_guard BEFORE DELETE ON public.maintenance_schedule FOR EACH ROW EXECUTE FUNCTION public.fn_maintenance_schedule_delete_guard_trg();


--
-- Name: maintenance_schedule trg_maintenance_schedule_touch; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_maintenance_schedule_touch BEFORE UPDATE ON public.maintenance_schedule FOR EACH ROW EXECUTE FUNCTION public.fn_touch_updated_at();


--
-- Name: maintenance_types trg_maintenance_types_deactivate; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_maintenance_types_deactivate BEFORE UPDATE OF is_active ON public.maintenance_types FOR EACH ROW EXECUTE FUNCTION public.fn_maintenance_types_deactivate_trg();


--
-- Name: maintenance_types trg_maintenance_types_touch; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_maintenance_types_touch BEFORE UPDATE ON public.maintenance_types FOR EACH ROW EXECUTE FUNCTION public.fn_touch_updated_at();


--
-- Name: materials trg_materials_touch; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_materials_touch BEFORE UPDATE ON public.materials FOR EACH ROW EXECUTE FUNCTION public.fn_touch_updated_at();


--
-- Name: users trg_users_no_delete; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_users_no_delete BEFORE DELETE ON public.users FOR EACH ROW EXECUTE FUNCTION public.fn_users_no_delete_trg();


--
-- Name: users trg_users_touch; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_users_touch BEFORE UPDATE ON public.users FOR EACH ROW EXECUTE FUNCTION public.fn_touch_updated_at();


--
-- Name: work_order_materials trg_work_order_materials_delete; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_work_order_materials_delete BEFORE DELETE ON public.work_order_materials FOR EACH ROW EXECUTE FUNCTION public.fn_work_order_materials_delete_trg();


--
-- Name: work_order_materials trg_work_order_materials_insert; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_work_order_materials_insert BEFORE INSERT ON public.work_order_materials FOR EACH ROW EXECUTE FUNCTION public.fn_work_order_materials_insert_trg();


--
-- Name: work_order_materials trg_work_order_materials_no_update; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_work_order_materials_no_update BEFORE UPDATE ON public.work_order_materials FOR EACH ROW EXECUTE FUNCTION public.fn_work_order_materials_no_update_trg();


--
-- Name: work_orders trg_work_orders_brigade_overlap; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_work_orders_brigade_overlap BEFORE INSERT OR UPDATE ON public.work_orders FOR EACH ROW EXECUTE FUNCTION public.fn_work_orders_brigade_overlap_trg();


--
-- Name: work_orders trg_work_orders_dates; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_work_orders_dates BEFORE INSERT OR UPDATE ON public.work_orders FOR EACH ROW EXECUTE FUNCTION public.fn_work_orders_dates_trg();


--
-- Name: work_orders trg_work_orders_delete_guard; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_work_orders_delete_guard BEFORE DELETE ON public.work_orders FOR EACH ROW EXECUTE FUNCTION public.fn_work_orders_delete_guard_trg();


--
-- Name: work_orders trg_work_orders_equipment_active; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_work_orders_equipment_active BEFORE INSERT ON public.work_orders FOR EACH ROW EXECUTE FUNCTION public.fn_work_orders_equipment_active_trg();


--
-- Name: work_orders trg_work_orders_equipment_sync; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_work_orders_equipment_sync AFTER UPDATE OF status ON public.work_orders FOR EACH ROW EXECUTE FUNCTION public.fn_work_orders_equipment_sync_trg();


--
-- Name: work_orders trg_work_orders_number; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_work_orders_number BEFORE INSERT ON public.work_orders FOR EACH ROW EXECUTE FUNCTION public.fn_work_orders_number_trg();


--
-- Name: work_orders trg_work_orders_status; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_work_orders_status BEFORE UPDATE OF status ON public.work_orders FOR EACH ROW EXECUTE FUNCTION public.fn_work_orders_status_trg();


--
-- Name: work_orders trg_work_orders_status_history; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_work_orders_status_history AFTER INSERT OR UPDATE OF status ON public.work_orders FOR EACH ROW EXECUTE FUNCTION public.fn_work_orders_status_history_trg();


--
-- Name: audit_log fk_audit_user; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.audit_log
    ADD CONSTRAINT fk_audit_user FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: brigade_members fk_brigade_members_brigade; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.brigade_members
    ADD CONSTRAINT fk_brigade_members_brigade FOREIGN KEY (brigade_id) REFERENCES public.brigades(id) ON DELETE CASCADE;


--
-- Name: brigade_members fk_brigade_members_user; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.brigade_members
    ADD CONSTRAINT fk_brigade_members_user FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE RESTRICT;


--
-- Name: brigades fk_brigades_workshop; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.brigades
    ADD CONSTRAINT fk_brigades_workshop FOREIGN KEY (workshop_id) REFERENCES public.workshops(id) ON DELETE RESTRICT;


--
-- Name: equipment fk_equipment_created_by; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.equipment
    ADD CONSTRAINT fk_equipment_created_by FOREIGN KEY (created_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: equipment_status_history fk_equipment_history_changed_by; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.equipment_status_history
    ADD CONSTRAINT fk_equipment_history_changed_by FOREIGN KEY (changed_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: equipment_status_history fk_equipment_history_equipment; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.equipment_status_history
    ADD CONSTRAINT fk_equipment_history_equipment FOREIGN KEY (equipment_id) REFERENCES public.equipment(id) ON DELETE CASCADE;


--
-- Name: equipment_status_history fk_equipment_history_work_order; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.equipment_status_history
    ADD CONSTRAINT fk_equipment_history_work_order FOREIGN KEY (work_order_id) REFERENCES public.work_orders(id) ON DELETE SET NULL;


--
-- Name: equipment fk_equipment_updated_by; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.equipment
    ADD CONSTRAINT fk_equipment_updated_by FOREIGN KEY (updated_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: equipment fk_equipment_workshop; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.equipment
    ADD CONSTRAINT fk_equipment_workshop FOREIGN KEY (workshop_id) REFERENCES public.workshops(id) ON DELETE RESTRICT;


--
-- Name: refresh_tokens fk_refresh_tokens_user; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.refresh_tokens
    ADD CONSTRAINT fk_refresh_tokens_user FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;


--
-- Name: report_links fk_report_links_created_by; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.report_links
    ADD CONSTRAINT fk_report_links_created_by FOREIGN KEY (created_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: maintenance_schedule fk_schedule_brigade; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.maintenance_schedule
    ADD CONSTRAINT fk_schedule_brigade FOREIGN KEY (brigade_id) REFERENCES public.brigades(id) ON DELETE SET NULL;


--
-- Name: maintenance_schedule fk_schedule_created_by; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.maintenance_schedule
    ADD CONSTRAINT fk_schedule_created_by FOREIGN KEY (created_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: maintenance_schedule fk_schedule_equipment; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.maintenance_schedule
    ADD CONSTRAINT fk_schedule_equipment FOREIGN KEY (equipment_id) REFERENCES public.equipment(id) ON DELETE RESTRICT;


--
-- Name: maintenance_schedule fk_schedule_maintenance_type; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.maintenance_schedule
    ADD CONSTRAINT fk_schedule_maintenance_type FOREIGN KEY (maintenance_type_id) REFERENCES public.maintenance_types(id) ON DELETE RESTRICT;


--
-- Name: users fk_users_workshop; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.users
    ADD CONSTRAINT fk_users_workshop FOREIGN KEY (workshop_id) REFERENCES public.workshops(id) ON DELETE RESTRICT;


--
-- Name: work_order_status_history fk_wo_history_changed_by; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_order_status_history
    ADD CONSTRAINT fk_wo_history_changed_by FOREIGN KEY (changed_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: work_order_status_history fk_wo_history_work_order; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_order_status_history
    ADD CONSTRAINT fk_wo_history_work_order FOREIGN KEY (work_order_id) REFERENCES public.work_orders(id) ON DELETE CASCADE;


--
-- Name: work_order_materials fk_wom_material; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_order_materials
    ADD CONSTRAINT fk_wom_material FOREIGN KEY (material_id) REFERENCES public.materials(id) ON DELETE RESTRICT;


--
-- Name: work_order_materials fk_wom_work_order; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_order_materials
    ADD CONSTRAINT fk_wom_work_order FOREIGN KEY (work_order_id) REFERENCES public.work_orders(id) ON DELETE CASCADE;


--
-- Name: work_order_materials fk_wom_written_off_by; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_order_materials
    ADD CONSTRAINT fk_wom_written_off_by FOREIGN KEY (written_off_by) REFERENCES public.users(id) ON DELETE SET NULL;


--
-- Name: work_orders fk_work_orders_brigade; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_orders
    ADD CONSTRAINT fk_work_orders_brigade FOREIGN KEY (brigade_id) REFERENCES public.brigades(id) ON DELETE RESTRICT;


--
-- Name: work_orders fk_work_orders_created_by; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_orders
    ADD CONSTRAINT fk_work_orders_created_by FOREIGN KEY (created_by) REFERENCES public.users(id) ON DELETE RESTRICT;


--
-- Name: work_orders fk_work_orders_equipment; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_orders
    ADD CONSTRAINT fk_work_orders_equipment FOREIGN KEY (equipment_id) REFERENCES public.equipment(id) ON DELETE RESTRICT;


--
-- Name: work_orders fk_work_orders_maintenance_type; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_orders
    ADD CONSTRAINT fk_work_orders_maintenance_type FOREIGN KEY (maintenance_type_id) REFERENCES public.maintenance_types(id) ON DELETE RESTRICT;


--
-- Name: work_orders fk_work_orders_master; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_orders
    ADD CONSTRAINT fk_work_orders_master FOREIGN KEY (master_id) REFERENCES public.users(id) ON DELETE RESTRICT;


--
-- Name: work_orders fk_work_orders_schedule; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.work_orders
    ADD CONSTRAINT fk_work_orders_schedule FOREIGN KEY (schedule_id) REFERENCES public.maintenance_schedule(id) ON DELETE SET NULL;


--
-- PostgreSQL database dump complete
--

\unrestrict uJkAJ7so1lU1TFExM3Pr2TUc88TeHddYMVH8kz6NFIbZz0YyN6OJyH0bSwh77wB

