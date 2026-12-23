-- Run examples individually with bind values. Sections 13 and 14 change data.
-- Section 14 requires the stored procedures.
-- OMTS query portfolio. Bind variables use :name notation.

-- Basic selection, projection, ordering and pattern matching.
SELECT question_id, question_text, difficulty_level, marks
FROM questions
WHERE course_id=:course_id AND status='Approved'
  AND LOWER(question_text) LIKE '%'||LOWER(:search_text)||'%'
ORDER BY difficulty_level, updated_at DESC;

--Multi-table join: full question bank review queue.
SELECT q.question_id, c.course_code, q.topic_name, q.question_text,
       q.difficulty_level, u.first_name||' '||u.last_name contributor,
       q.status, q.created_at
FROM questions q
JOIN courses c ON c.course_id=q.course_id
JOIN users u ON u.user_id=q.created_by
WHERE q.status IN ('Submitted','UnderReview')
ORDER BY q.created_at;

--Outer join: all enrolled students including those without an attempt.
SELECT u.user_id, u.username, t.test_title, a.status, a.percentage
FROM tests t
JOIN user_courses uc ON uc.course_id=t.course_id AND uc.role_in_course='STUDENT'
JOIN users u ON u.user_id=uc.user_id
LEFT JOIN test_attempts a ON a.test_id=t.test_id AND a.student_id=u.user_id
WHERE t.test_id=:test_id
ORDER BY u.username;

--GROUP BY and HAVING: tests with low class averages and enough evidence.
SELECT t.test_id, t.test_title, COUNT(*) attempts, ROUND(AVG(a.percentage),2) average_pct
FROM tests t JOIN test_attempts a ON a.test_id=t.test_id
WHERE a.is_submitted=1
GROUP BY t.test_id,t.test_title
HAVING COUNT(*)>=2 AND AVG(a.percentage)<60;

--Correlated subquery: attempts above their test's class average.
SELECT a.attempt_id,u.username,t.test_title,a.percentage
FROM test_attempts a JOIN users u ON u.user_id=a.student_id
JOIN tests t ON t.test_id=a.test_id
WHERE a.percentage > (SELECT AVG(x.percentage) FROM test_attempts x
                       WHERE x.test_id=a.test_id AND x.is_submitted=1);

--IN subquery: contributors with at least one approved hard question.
SELECT user_id,username,email FROM users
WHERE user_id IN (SELECT created_by FROM questions
                  WHERE difficulty_level='Hard' AND status='Approved');

--NOT EXISTS: approved questions unused by any test.
SELECT q.question_id,q.question_text FROM questions q
WHERE q.status='Approved' AND NOT EXISTS
  (SELECT 1 FROM test_questions tq WHERE tq.question_id=q.question_id);

--Set operations. Users that instruct or assist, excluding administrators.
SELECT u.user_id,u.username FROM users u JOIN user_courses uc ON uc.user_id=u.user_id
WHERE uc.role_in_course='INSTRUCTOR'
UNION
SELECT u.user_id,u.username FROM users u JOIN user_courses uc ON uc.user_id=u.user_id
WHERE uc.role_in_course='TA'
MINUS
SELECT user_id,username FROM users WHERE role_name='ADMIN';

--Students enrolled in both courses (INTERSECT demonstration).
SELECT user_id FROM user_courses WHERE course_id=:course_one AND role_in_course='STUDENT'
INTERSECT
SELECT user_id FROM user_courses WHERE course_id=:course_two AND role_in_course='STUDENT';

--CASE and aggregation: score distribution.
SELECT CASE WHEN percentage>=80 THEN 'Distinction'
            WHEN percentage>=60 THEN 'First class'
            WHEN percentage>=40 THEN 'Pass' ELSE 'Needs improvement' END band,
       COUNT(*) students
FROM test_attempts WHERE test_id=:test_id AND is_submitted=1
GROUP BY CASE WHEN percentage>=80 THEN 'Distinction'
              WHEN percentage>=60 THEN 'First class'
              WHEN percentage>=40 THEN 'Pass' ELSE 'Needs improvement' END;

--Window functions: rank without losing individual rows.
SELECT username,total_marks_obtained,percentage,
       DENSE_RANK() OVER(ORDER BY total_marks_obtained DESC,time_taken_minutes) class_rank
FROM v_test_results WHERE test_id=:test_id;

--Question analysis view.
SELECT question_id,question_text,responses,correct_count,accuracy_pct
FROM v_question_analysis WHERE test_id=:test_id ORDER BY accuracy_pct NULLS FIRST;

--Student history view.
SELECT test_title,course_code,total_marks_obtained,total_marks,percentage,result,submission_time
FROM v_test_results WHERE student_id=:student_id ORDER BY submission_time DESC;

--Transaction example: create a draft test atomically.
SAVEPOINT before_test;
INSERT INTO tests(test_id,test_title,course_id,created_by,instructions,total_marks,passing_marks,
  time_limit_minutes,test_mode,access_window_start,access_window_end,status)
VALUES(:test_id,:title,:course_id,:creator,:instructions,:total,:passing,:minutes,'FLEXIBLE',
       :window_start,:window_end,'Draft');
-- Add approved questions with INSERT INTO test_questions ...; then COMMIT.
-- On validation failure: ROLLBACK TO before_test;

--PL/SQL procedure call examples.
DECLARE v_attempt NUMBER;
BEGIN sp_start_attempt(:test_id,:student_id,v_attempt); :attempt_id:=v_attempt; END;
/
BEGIN sp_save_response(:attempt_id,:question_id,:option_id,:marked_for_review); END;
/
BEGIN sp_submit_attempt(:attempt_id,0); END;
/
