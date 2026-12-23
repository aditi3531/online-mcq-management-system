-- Workflow and transactional business operations.
CREATE OR REPLACE PROCEDURE sp_review_question(
  p_question_id IN NUMBER,
  p_reviewer_id IN NUMBER,
  p_action IN VARCHAR2,
  p_comments IN VARCHAR2 DEFAULT NULL
) IS
  v_role VARCHAR2(20);
  v_status VARCHAR2(15);
  v_log_id NUMBER;
BEGIN
  SELECT role_name INTO v_role FROM users
   WHERE user_id=p_reviewer_id AND status='ACTIVE';
  IF v_role NOT IN ('INSTRUCTOR','ADMIN') THEN
     RAISE_APPLICATION_ERROR(-20001, 'Only an instructor or administrator may review questions');
  END IF;
  IF UPPER(p_action) NOT IN ('APPROVED','REJECTED','UNDER_REVIEW') THEN
     RAISE_APPLICATION_ERROR(-20002, 'Invalid review action');
  END IF;

  SELECT status INTO v_status FROM questions WHERE question_id=p_question_id FOR UPDATE;
  IF v_status NOT IN ('Submitted','UnderReview') THEN
    RAISE_APPLICATION_ERROR(-20003, 'Question is not available for review');
  END IF;

  UPDATE questions SET status=CASE UPPER(p_action)
            WHEN 'APPROVED' THEN 'Approved'
            WHEN 'REJECTED' THEN 'Rejected'
            ELSE 'UnderReview' END,
          reviewed_by=p_reviewer_id,
          review_comments=p_comments, updated_at=SYSTIMESTAMP
   WHERE question_id=p_question_id;
  SELECT NVL(MAX(log_id),0)+1 INTO v_log_id FROM audit_logs;
  INSERT INTO audit_logs(log_id, user_id, action, entity, entity_id, details)
  VALUES (v_log_id, p_reviewer_id, 'REVIEW_'||UPPER(p_action), 'QUESTION',
           p_question_id, p_comments);
  COMMIT;
EXCEPTION WHEN OTHERS THEN ROLLBACK; RAISE;
END;
/

CREATE OR REPLACE PROCEDURE sp_start_attempt(
  p_test_id IN NUMBER,
  p_student_id IN NUMBER,
  p_attempt_id OUT NUMBER
) IS
BEGIN
  IF fn_test_available(p_test_id, p_student_id)=0 THEN
     RAISE_APPLICATION_ERROR(-20010, 'Test is unavailable, expired, or already attempted');
  END IF;
  SELECT NVL(MAX(attempt_id),0)+1 INTO p_attempt_id FROM test_attempts;
  INSERT INTO test_attempts(attempt_id, test_id, student_id)
  VALUES (p_attempt_id, p_test_id, p_student_id);

  INSERT INTO student_responses(attempt_id, question_id)
  SELECT p_attempt_id, question_id FROM test_questions WHERE test_id=p_test_id;
  COMMIT;
EXCEPTION
  WHEN DUP_VAL_ON_INDEX THEN ROLLBACK; RAISE_APPLICATION_ERROR(-20011, 'Only one attempt is allowed');
  WHEN OTHERS THEN ROLLBACK; RAISE;
END;
/

CREATE OR REPLACE PROCEDURE sp_save_response(
  p_attempt_id IN NUMBER,
  p_question_id IN NUMBER,
  p_option_id IN NUMBER,
  p_marked_for_review IN NUMBER DEFAULT 0
) IS
  v_submitted NUMBER;
  v_deadline TIMESTAMP;
  v_valid NUMBER;
BEGIN
  SELECT is_submitted INTO v_submitted FROM test_attempts
   WHERE attempt_id=p_attempt_id FOR UPDATE;
  v_deadline := fn_attempt_deadline(p_attempt_id);
  IF v_submitted=1 OR SYSTIMESTAMP > v_deadline THEN
     RAISE_APPLICATION_ERROR(-20012, 'Attempt is closed');
  END IF;
  SELECT COUNT(*) INTO v_valid
     FROM question_options WHERE option_id=p_option_id AND question_id=p_question_id;
  IF p_option_id IS NOT NULL AND v_valid=0 THEN
     RAISE_APPLICATION_ERROR(-20013, 'Option does not belong to this question');
  END IF;
  UPDATE student_responses SET selected_option_id=p_option_id,
          is_marked_for_review=p_marked_for_review, answered_at=SYSTIMESTAMP
   WHERE attempt_id=p_attempt_id AND question_id=p_question_id;
  IF SQL%ROWCOUNT=0 THEN RAISE_APPLICATION_ERROR(-20014, 'Question is not part of attempt'); END IF;
  COMMIT;
EXCEPTION WHEN OTHERS THEN ROLLBACK; RAISE;
END;
/

CREATE OR REPLACE PROCEDURE sp_submit_attempt(
  p_attempt_id IN NUMBER,
  p_auto_submitted IN NUMBER DEFAULT 0
) IS
  v_test_id NUMBER;
  v_submitted NUMBER;
  v_score NUMBER;
  v_total NUMBER;
BEGIN
  SELECT test_id, is_submitted INTO v_test_id, v_submitted
     FROM test_attempts WHERE attempt_id=p_attempt_id FOR UPDATE;
  IF v_submitted=1 THEN RAISE_APPLICATION_ERROR(-20020, 'Attempt was already submitted'); END IF;

  UPDATE student_responses sr SET (is_correct, marks_awarded) = (
    SELECT CASE WHEN qo.is_correct=1 THEN 1 ELSE 0 END,
           CASE WHEN qo.is_correct=1 THEN tq.marks_assigned
                WHEN sr.selected_option_id IS NULL THEN 0 ELSE -t.negative_marking END
      FROM test_attempts a
      JOIN tests t ON t.test_id=a.test_id
      JOIN test_questions tq ON tq.test_id=t.test_id AND tq.question_id=sr.question_id
      LEFT JOIN question_options qo ON qo.option_id=sr.selected_option_id
     WHERE a.attempt_id=sr.attempt_id
  ) WHERE sr.attempt_id=p_attempt_id;

  SELECT GREATEST(0, NVL(SUM(marks_awarded),0)) INTO v_score
    FROM student_responses WHERE attempt_id=p_attempt_id;
  SELECT total_marks INTO v_total FROM tests WHERE test_id=v_test_id;

  UPDATE test_attempts SET submission_time=SYSTIMESTAMP,
          time_taken_minutes=ROUND((CAST(SYSTIMESTAMP AS DATE)-CAST(start_time AS DATE))*1440,2),
          total_marks_obtained=v_score, percentage=fn_calculate_percentage(v_score,v_total),
          is_submitted=1, is_auto_submitted=p_auto_submitted, status='EVALUATED'
   WHERE attempt_id=p_attempt_id;
  COMMIT;
EXCEPTION WHEN OTHERS THEN ROLLBACK; RAISE;
END;
/

CREATE OR REPLACE PROCEDURE sp_publish_test(p_test_id IN NUMBER, p_user_id IN NUMBER) IS
  v_count NUMBER; v_sum NUMBER; v_total NUMBER; v_creator NUMBER; v_status VARCHAR2(12);
BEGIN
  SELECT total_marks, created_by, status INTO v_total, v_creator, v_status
    FROM tests WHERE test_id=p_test_id FOR UPDATE;
  IF v_creator<>p_user_id OR v_status<>'Draft' THEN
    RAISE_APPLICATION_ERROR(-20030, 'Only the creator may publish a draft test');
  END IF;
  SELECT COUNT(*), NVL(SUM(tq.marks_assigned),0) INTO v_count, v_sum
    FROM test_questions tq JOIN questions q ON q.question_id=tq.question_id
   WHERE tq.test_id=p_test_id AND q.status='Approved';
  IF v_count=0 OR v_sum<>v_total THEN
    RAISE_APPLICATION_ERROR(-20031, 'Approved questions and assigned marks must equal total marks');
  END IF;
  UPDATE tests SET status='Published', published_at=SYSTIMESTAMP WHERE test_id=p_test_id;
  COMMIT;
EXCEPTION WHEN OTHERS THEN ROLLBACK; RAISE;
END;
/
CREATE OR REPLACE PROCEDURE sp_print_test_statistics(p_course_id IN NUMBER) IS
  CURSOR c_tests IS
     SELECT t.test_title, COUNT(a.attempt_id) attempts,
            ROUND(AVG(a.percentage),2) average_pct,
            ROUND(MAX(a.percentage),2) highest_pct,
            ROUND(MIN(a.percentage),2) lowest_pct
       FROM tests t LEFT JOIN test_attempts a
         ON a.test_id=t.test_id AND a.is_submitted=1
      WHERE t.course_id=p_course_id
      GROUP BY t.test_id, t.test_title ORDER BY t.test_title;
BEGIN
  FOR r IN c_tests LOOP
     DBMS_OUTPUT.PUT_LINE(RPAD(r.test_title,30)||' attempts='||r.attempts||
       ' avg='||NVL(r.average_pct,0)||' high='||NVL(r.highest_pct,0)||
       ' low='||NVL(r.lowest_pct,0));
  END LOOP;
END;
/
CREATE OR REPLACE PROCEDURE sp_print_student_weak_topics(
  p_student_id IN NUMBER, p_below_pct IN NUMBER DEFAULT 60
) IS
  CURSOR c_topics(cp_student NUMBER) IS
     SELECT q.topic_name, COUNT(*) answered,
             ROUND(100*SUM(CASE WHEN sr.is_correct=1 THEN 1 ELSE 0 END)/COUNT(*),2) accuracy
       FROM student_responses sr
       JOIN test_attempts a ON a.attempt_id=sr.attempt_id
       JOIN questions q ON q.question_id=sr.question_id
      WHERE a.student_id=cp_student AND a.is_submitted=1
      GROUP BY q.topic_name;
BEGIN
  FOR r IN c_topics(p_student_id) LOOP
     IF r.accuracy < p_below_pct THEN
       DBMS_OUTPUT.PUT_LINE(r.topic_name||': '||r.accuracy||'% ('||r.answered||' questions)');
     END IF;
  END LOOP;
END;
/
CREATE OR REPLACE PROCEDURE sp_expire_overdue_attempts IS
  CURSOR c_overdue IS
     SELECT attempt_id FROM test_attempts
      WHERE is_submitted=0 AND fn_attempt_deadline(attempt_id)<SYSTIMESTAMP;
BEGIN
  FOR r IN c_overdue LOOP
     sp_submit_attempt(r.attempt_id, 1);
  END LOOP;
END;
/
