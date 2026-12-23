-- Keep modification timestamps reliable.
CREATE OR REPLACE TRIGGER trg_users_updated
BEFORE UPDATE ON users FOR EACH ROW
BEGIN :NEW.updated_at := SYSTIMESTAMP; END;
/

CREATE OR REPLACE TRIGGER trg_questions_updated
BEFORE UPDATE ON questions FOR EACH ROW
DECLARE
  v_correct NUMBER;
  v_matching NUMBER;
BEGIN
  IF :NEW.status='Approved' AND :OLD.status<>'Approved' THEN
     SELECT COUNT(*), NVL(SUM(CASE WHEN is_correct=1 AND option_label=:NEW.correct_answer_char THEN 1 ELSE 0 END),0)
       INTO v_correct, v_matching FROM question_options
      WHERE question_id=:NEW.question_id AND is_correct=1;
     IF v_correct<>1 OR v_matching<>1 THEN
       RAISE_APPLICATION_ERROR(-20041,'Approval requires exactly one correct option matching correct_answer_char');
     END IF;
  END IF;
  :NEW.updated_at := SYSTIMESTAMP;
END;
/

CREATE OR REPLACE TRIGGER trg_question_audit
AFTER INSERT OR UPDATE OR DELETE ON questions FOR EACH ROW
DECLARE
  v_log_id NUMBER;
  v_action VARCHAR2(30);
  v_details VARCHAR2(4000);
BEGIN
  v_action := CASE WHEN INSERTING THEN 'CREATE' WHEN UPDATING THEN 'UPDATE' ELSE 'DELETE' END;
  v_details := CASE WHEN UPDATING THEN 'status: '||:OLD.status||' -> '||:NEW.status ELSE NULL END;
  SELECT NVL(MAX(log_id),0)+1 INTO v_log_id FROM audit_logs;
  INSERT INTO audit_logs(log_id, user_id, action, entity, entity_id, details)
  VALUES (v_log_id, COALESCE(:NEW.created_by,:OLD.created_by),
     v_action,
     'QUESTION', COALESCE(:NEW.question_id,:OLD.question_id),
     v_details);
END;
/

CREATE OR REPLACE TRIGGER trg_test_audit
AFTER INSERT OR UPDATE OR DELETE ON tests FOR EACH ROW
DECLARE
  v_log_id NUMBER;
  v_action VARCHAR2(30);
  v_details VARCHAR2(4000);
BEGIN
  v_action := CASE WHEN INSERTING THEN 'CREATE' WHEN UPDATING THEN 'UPDATE' ELSE 'DELETE' END;
  v_details := CASE WHEN UPDATING THEN 'status: '||:OLD.status||' -> '||:NEW.status ELSE NULL END;
  SELECT NVL(MAX(log_id),0)+1 INTO v_log_id FROM audit_logs;
  INSERT INTO audit_logs(log_id, user_id, action, entity, entity_id, details)
  VALUES (v_log_id, COALESCE(:NEW.created_by,:OLD.created_by),
     v_action,
     'TEST', COALESCE(:NEW.test_id,:OLD.test_id),
     v_details);
END;
/

CREATE OR REPLACE TRIGGER trg_attempt_audit
AFTER INSERT OR UPDATE OF is_submitted ON test_attempts FOR EACH ROW
DECLARE
  v_log_id NUMBER;
  v_action VARCHAR2(30);
  v_details VARCHAR2(4000);
BEGIN
  v_action := CASE WHEN INSERTING THEN 'START_ATTEMPT' ELSE 'SUBMIT_ATTEMPT' END;
  v_details := CASE WHEN UPDATING THEN 'auto='||:NEW.is_auto_submitted||', score='||:NEW.total_marks_obtained ELSE NULL END;
  SELECT NVL(MAX(log_id),0)+1 INTO v_log_id FROM audit_logs;
  INSERT INTO audit_logs(log_id, user_id, action, entity, entity_id, details)
  VALUES (v_log_id, :NEW.student_id,
     v_action,
     'TEST_ATTEMPT', :NEW.attempt_id,
     v_details);
END;
/
