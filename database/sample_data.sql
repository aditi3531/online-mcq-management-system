SET DEFINE OFF
-- Sample data for the simplified ten-table schema.
-- Every sample account uses the password demo123.
INSERT INTO users(user_id,username,email,password_hash,first_name,last_name,phone,role_name)
VALUES(1,'admin','admin@omts.edu','d3ad9315b7be5dd53b31a273b3b3aba5defe700808305aa16a3062b76658a791','System','Admin','9000000001','ADMIN');
INSERT INTO users(user_id,username,email,password_hash,first_name,last_name,phone,role_name)
VALUES(2,'instructor','instructor@omts.edu','d3ad9315b7be5dd53b31a273b3b3aba5defe700808305aa16a3062b76658a791','Anita','Sharma','9000000002','INSTRUCTOR');
INSERT INTO users(user_id,username,email,password_hash,first_name,last_name,phone,role_name)
VALUES(3,'ta','ta@omts.edu','d3ad9315b7be5dd53b31a273b3b3aba5defe700808305aa16a3062b76658a791','Rohan','Mehta','9000000003','TA');
INSERT INTO users(user_id,username,email,password_hash,first_name,last_name,phone,role_name)
VALUES(4,'student','student@omts.edu','d3ad9315b7be5dd53b31a273b3b3aba5defe700808305aa16a3062b76658a791','Meera','Nair','9000000004','STUDENT');
INSERT INTO users(user_id,username,email,password_hash,first_name,last_name,phone,role_name)
VALUES(5,'student2','student2@omts.edu','d3ad9315b7be5dd53b31a273b3b3aba5defe700808305aa16a3062b76658a791', 'Kabir','Singh','9000000005','STUDENT');

INSERT INTO courses(course_id,course_code,course_name,department,semester,credits)
VALUES (1,'CSF2242','Database Systems','Computer Science',4,4);
INSERT INTO courses(course_id,course_code,course_name,department,semester,credits)
VALUES (2,'CSF2201','Data Structures','Computer Science',3,4);

INSERT INTO user_courses(user_id,course_id,role_in_course)
SELECT u.user_id,c.course_id,u.role_name FROM users u CROSS JOIN courses c
WHERE u.username IN ('instructor','ta','student','student2') AND c.course_code='CSF2242';

DECLARE
  v_course NUMBER; v_ta NUMBER; v_inst NUMBER; v_q NUMBER;
  PROCEDURE add_question(p_topic VARCHAR2,p_text VARCHAR2,p_diff VARCHAR2,p_correct CHAR,p_explain VARCHAR2 ) IS
  BEGIN
    SELECT NVL(MAX(question_id),0)+1 INTO v_q FROM questions;
    INSERT INTO questions(question_id,question_text,topic_name,difficulty_level,marks,course_id,
                          created_by,reviewed_by,status,correct_answer_char,explanation)
    VALUES(v_q,p_text,p_topic,p_diff,2,v_course,v_ta,v_inst,'Draft',p_correct,p_explain);
  END;
  PROCEDURE add_option(p_label CHAR,p_text VARCHAR2,p_correct NUMBER) IS
    v_option NUMBER;
  BEGIN
    SELECT NVL(MAX(option_id),0)+1 INTO v_option FROM question_options;
    INSERT INTO question_options(option_id,question_id,option_label,option_text,is_correct)
    VALUES(v_option,v_q,p_label,p_text,p_correct);
  END;
  PROCEDURE approve_question IS
  BEGIN UPDATE questions SET status='Approved' WHERE question_id=v_q; END;
BEGIN
  SELECT course_id INTO v_course FROM courses WHERE course_code='CSF2242';
  SELECT user_id INTO v_ta FROM users WHERE username='ta';
  SELECT user_id INTO v_inst FROM users WHERE username='instructor';

  add_question('Relational Model','Which key uniquely identifies every tuple in a relation?','Easy','B','A primary key uniquely identifies a tuple and cannot contain NULL values.');
  add_option('A','Foreign key',0); add_option('B','Primary key',1); add_option('C','Partial key',0); add_option('D','Non-key attribute',0); approve_question;

  add_question('SQL','Which clause filters groups after aggregation?','Easy','C','HAVING filters grouped rows, while WHERE filters input rows.');
  add_option('A','WHERE',0); add_option('B','ORDER BY',0); add_option('C','HAVING',1); add_option('D','DISTINCT',0); approve_question;

  add_question('Normalization','A relation is in BCNF when every non-trivial determinant is what?','Hard','A','BCNF requires every determinant of a non-trivial functional dependency to be a superkey.');
  add_option('A','A superkey',1); add_option('B','A foreign key',0); add_option('C','Prime only',0); add_option('D','Nullable',0); approve_question;

  add_question('Transactions','Which ACID property makes committed changes survive a crash?','Medium','D','Durability guarantees that committed changes persist despite later failures.');
  add_option('A','Atomicity',0); add_option('B','Consistency',0); add_option('C','Isolation',0); add_option ('D','Durability',1); approve_question;

  add_question('SQL','What does a LEFT OUTER JOIN preserve?','Medium','A','It preserves every row from the left input and adds matching right-side values or NULLs.');
  add_option('A','Every left-side row',1); add_option('B','Only matching rows',0); add_option('C','Every right-side row only',0); add_option('D','No duplicate rows',0); approve_question;
END;
/

DECLARE
  v_course NUMBER; v_inst NUMBER; v_test NUMBER;
BEGIN
  SELECT course_id INTO v_course FROM courses WHERE course_code='CSF2242';
  SELECT user_id INTO v_inst FROM users WHERE username='instructor';
  SELECT NVL(MAX(test_id),0)+1 INTO v_test FROM tests;
  INSERT INTO tests(test_id,test_title,course_id,created_by,instructions,total_marks,passing_marks,
    time_limit_minutes,test_mode,access_window_start,access_window_end,shuffle_questions,
    shuffle_options,negative_marking,show_results,show_explanation,status,published_at)
  VALUES(v_test,'Database Fundamentals Quiz',v_course,v_inst,'Select the best answer. One attempt only.',10,5,
    20,'FLEXIBLE',SYSTIMESTAMP-INTERVAL '30' DAY,SYSTIMESTAMP+INTERVAL '365' DAY(3),1,1,.25,1,1,'Active', SYSTIMESTAMP);

  INSERT INTO test_questions(test_id,question_id,sequence_no,marks_assigned)
  SELECT v_test,question_id,ROW_NUMBER() OVER(ORDER BY question_id),marks
  FROM questions WHERE course_id=v_course AND status='Approved';
END;
/

DECLARE
  v_test NUMBER;
  v_student NUMBER;
  v_attempt NUMBER;
BEGIN
  SELECT test_id INTO v_test FROM tests
  WHERE test_title='Database Fundamentals Quiz';
  SELECT user_id INTO v_student FROM users WHERE username='student2';

  sp_start_attempt(v_test, v_student, v_attempt);
  FOR r IN (
     SELECT tq.question_id, qo.option_id
     FROM test_questions tq
     JOIN question_options qo ON qo.question_id=tq.question_id
     WHERE tq.test_id=v_test AND qo.is_correct=1
  ) LOOP
     sp_save_response(v_attempt, r.question_id, r.option_id, 0);
  END LOOP;
  sp_submit_attempt(v_attempt, 0);
END;
/
COMMIT;
