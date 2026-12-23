-- Reusable OMTS functions.
CREATE OR REPLACE FUNCTION fn_calculate_percentage(
  p_marks IN NUMBER, p_total IN NUMBER
) RETURN NUMBER DETERMINISTIC IS
BEGIN
  IF p_total IS NULL OR p_total <= 0 THEN RETURN 0; END IF;
  RETURN ROUND(GREATEST(0, LEAST(100, p_marks * 100 / p_total)), 2);
END;
/

CREATE OR REPLACE FUNCTION fn_test_available(
  p_test_id IN NUMBER, p_student_id IN NUMBER
) RETURN NUMBER IS
  v_count NUMBER;
  v_mode VARCHAR2(10);
  v_start TIMESTAMP;
  v_end TIMESTAMP;
  v_status VARCHAR2(12);
BEGIN
  SELECT test_mode, NVL(start_datetime, access_window_start),
         NVL(end_datetime, access_window_end), status
    INTO v_mode, v_start, v_end, v_status
    FROM tests WHERE test_id=p_test_id;

  IF v_status NOT IN ('Published','Active') OR SYSTIMESTAMP NOT BETWEEN v_start AND v_end THEN
    RETURN 0;
  END IF;

  SELECT COUNT(*) INTO v_count
    FROM test_attempts WHERE test_id=p_test_id AND student_id=p_student_id;
  IF v_count > 0 THEN RETURN 0; END IF;

  SELECT COUNT(*) INTO v_count
     FROM user_courses uc JOIN tests t ON t.course_id=uc.course_id
   WHERE t.test_id=p_test_id AND uc.user_id=p_student_id AND uc.role_in_course='STUDENT';
  RETURN CASE WHEN v_count=1 THEN 1 ELSE 0 END;
EXCEPTION
  WHEN NO_DATA_FOUND THEN RETURN 0;
END;
/

CREATE OR REPLACE FUNCTION fn_attempt_deadline(
  p_attempt_id IN NUMBER
) RETURN TIMESTAMP IS
  v_mode VARCHAR2(10);
  v_end TIMESTAMP;
  v_start TIMESTAMP;
  v_limit NUMBER;
BEGIN
  SELECT t.test_mode, t.end_datetime, a.start_time, t.time_limit_minutes
     INTO v_mode, v_end, v_start, v_limit
     FROM test_attempts a JOIN tests t ON t.test_id=a.test_id
   WHERE a.attempt_id=p_attempt_id;
  IF v_mode='FIXED' THEN RETURN v_end; END IF;
  RETURN v_start + NUMTODSINTERVAL(v_limit, 'MINUTE');
END;
/

CREATE OR REPLACE FUNCTION fn_student_rank(
  p_test_id IN NUMBER, p_student_id IN NUMBER
) RETURN NUMBER IS
  v_rank NUMBER;
BEGIN
  SELECT student_rank INTO v_rank FROM (
     SELECT student_id, DENSE_RANK() OVER (ORDER BY total_marks_obtained DESC) student_rank
     FROM test_attempts WHERE test_id=p_test_id AND is_submitted=1
  ) WHERE student_id=p_student_id;
  RETURN v_rank;
EXCEPTION WHEN NO_DATA_FOUND THEN RETURN NULL;
END;
/
