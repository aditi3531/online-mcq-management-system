-- OMTS simplified Oracle 12c+ schema.
-- Ten tables cover the mini-project while retaining normalization, constraints,
-- joins, transactions, PL/SQL, triggers, and reporting examples.
SET DEFINE OFF;

CREATE TABLE users (
  user_id NUMBER PRIMARY KEY,
  username VARCHAR2(50) NOT NULL UNIQUE,
  email VARCHAR2(120) NOT NULL UNIQUE,
  password_hash VARCHAR2(128) NOT NULL,
  first_name VARCHAR2(60) NOT NULL,
  last_name VARCHAR2(60) NOT NULL,
  phone VARCHAR2(20),
  role_name VARCHAR2(20) NOT NULL,
  status VARCHAR2(15) DEFAULT 'ACTIVE' NOT NULL,
  created_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  updated_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT ck_user_role CHECK (role_name IN ('ADMIN','INSTRUCTOR','TA','STUDENT')),
  CONSTRAINT ck_user_status CHECK (status IN ('ACTIVE','INACTIVE','LOCKED'))
);

CREATE TABLE courses (
  course_id NUMBER PRIMARY KEY,
  course_code VARCHAR2(20) NOT NULL UNIQUE,
  course_name VARCHAR2(120) NOT NULL,
  department VARCHAR2(80) NOT NULL,
  semester NUMBER(2) NOT NULL,
  credits NUMBER(2,1) NOT NULL,
  CONSTRAINT ck_course_sem CHECK (semester BETWEEN 1 AND 12),
  CONSTRAINT ck_course_credits CHECK (credits > 0)
);

CREATE TABLE user_courses (
  user_id NUMBER NOT NULL REFERENCES users(user_id) ON DELETE CASCADE,
  course_id NUMBER NOT NULL REFERENCES courses(course_id) ON DELETE CASCADE,
  role_in_course VARCHAR2(20) NOT NULL,
  enrolled_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT pk_user_courses PRIMARY KEY (user_id, course_id),
  CONSTRAINT ck_course_role CHECK (role_in_course IN ('INSTRUCTOR','TA','STUDENT'))
);

CREATE TABLE questions (
  question_id NUMBER PRIMARY KEY,
  question_text VARCHAR2(2000) NOT NULL,
  topic_name VARCHAR2(100) NOT NULL,
  difficulty_level VARCHAR2(10) NOT NULL,
  marks NUMBER(6,2) DEFAULT 1 NOT NULL,
  course_id NUMBER NOT NULL REFERENCES courses(course_id),
  created_by NUMBER NOT NULL REFERENCES users(user_id),
  reviewed_by NUMBER REFERENCES users(user_id),
  status VARCHAR2(15) DEFAULT 'Draft' NOT NULL,
  correct_answer_char CHAR(1) NOT NULL,
  explanation VARCHAR2(2000),
  review_comments VARCHAR2(1000),
  created_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  updated_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT ck_question_difficulty CHECK (difficulty_level IN ('Easy','Medium','Hard')),
  CONSTRAINT ck_question_marks CHECK (marks > 0),
  CONSTRAINT ck_question_status CHECK (status IN ('Draft','Submitted','UnderReview','Approved','Rejected','Archived')),
  CONSTRAINT ck_correct_char CHECK (correct_answer_char IN ('A','B','C','D'))
);

CREATE TABLE question_options (
  option_id NUMBER PRIMARY KEY,
  question_id NUMBER NOT NULL REFERENCES questions(question_id) ON DELETE CASCADE,
  option_label CHAR(1) NOT NULL,
  option_text VARCHAR2(1000) NOT NULL,
  is_correct NUMBER(1) DEFAULT 0 NOT NULL,
  CONSTRAINT uq_question_option UNIQUE (question_id, option_label),
  CONSTRAINT ck_option_label CHECK (option_label IN ('A','B','C','D')),
  CONSTRAINT ck_option_correct CHECK (is_correct IN (0,1))
);

CREATE TABLE tests (
  test_id NUMBER PRIMARY KEY,
  test_title VARCHAR2(200) NOT NULL,
  course_id NUMBER NOT NULL REFERENCES courses(course_id),
  created_by NUMBER NOT NULL REFERENCES users(user_id),
  instructions VARCHAR2(2000),
  total_marks NUMBER(8,2) NOT NULL,
  passing_marks NUMBER(8,2) NOT NULL,
  time_limit_minutes NUMBER(5),
  test_mode VARCHAR2(10) NOT NULL,
  start_datetime TIMESTAMP,
  end_datetime TIMESTAMP,
  access_window_start TIMESTAMP,
  access_window_end TIMESTAMP,
  shuffle_questions NUMBER(1) DEFAULT 0 NOT NULL,
  shuffle_options NUMBER(1) DEFAULT 0 NOT NULL,
  negative_marking NUMBER(6,2) DEFAULT 0 NOT NULL,
  show_results NUMBER(1) DEFAULT 1 NOT NULL,
  show_explanation NUMBER(1) DEFAULT 1 NOT NULL,
  status VARCHAR2(12) DEFAULT 'Draft' NOT NULL,
  created_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  published_at TIMESTAMP,
  CONSTRAINT ck_test_mode CHECK (test_mode IN ('FIXED','FLEXIBLE')),
  CONSTRAINT ck_test_status CHECK (status IN ('Draft','Published','Active','Completed','Archived')),
  CONSTRAINT ck_test_marks CHECK (total_marks > 0 AND passing_marks BETWEEN 0 AND total_marks),
  CONSTRAINT ck_test_time CHECK (time_limit_minutes IS NULL OR time_limit_minutes > 0),
  CONSTRAINT ck_test_flags CHECK (shuffle_questions IN (0,1) AND shuffle_options IN (0,1) AND show_results IN (0,1) AND show_explanation IN (0,1)),
  CONSTRAINT ck_test_schedule CHECK (
    (test_mode='FIXED' AND start_datetime IS NOT NULL AND end_datetime > start_datetime) OR
    (test_mode='FLEXIBLE' AND access_window_start IS NOT NULL AND access_window_end > access_window_start AND time_limit_minutes IS NOT NULL)
  )
);

CREATE TABLE test_questions (
  test_id NUMBER NOT NULL REFERENCES tests(test_id) ON DELETE CASCADE,
  question_id NUMBER NOT NULL REFERENCES questions(question_id),
  sequence_no NUMBER(5) NOT NULL,
  marks_assigned NUMBER(6,2) NOT NULL,
  CONSTRAINT pk_test_questions PRIMARY KEY (test_id, question_id),
  CONSTRAINT uq_test_sequence UNIQUE (test_id, sequence_no),
  CONSTRAINT ck_assigned_marks CHECK (marks_assigned > 0)
);

CREATE TABLE test_attempts (
  attempt_id NUMBER PRIMARY KEY,
  test_id NUMBER NOT NULL REFERENCES tests(test_id),
  student_id NUMBER NOT NULL REFERENCES users(user_id),
  start_time TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  submission_time TIMESTAMP,
  time_taken_minutes NUMBER(7,2),
  total_marks_obtained NUMBER(8,2) DEFAULT 0 NOT NULL,
  percentage NUMBER(5,2) DEFAULT 0 NOT NULL,
  is_submitted NUMBER(1) DEFAULT 0 NOT NULL,
  is_auto_submitted NUMBER(1) DEFAULT 0 NOT NULL,
  status VARCHAR2(15) DEFAULT 'IN_PROGRESS' NOT NULL,
  CONSTRAINT uq_test_attempt UNIQUE (test_id, student_id),
  CONSTRAINT ck_attempt_flags CHECK (is_submitted IN (0,1) AND is_auto_submitted IN (0,1)),
  CONSTRAINT ck_attempt_status CHECK (status IN ('IN_PROGRESS','EVALUATED','EXPIRED')),
  CONSTRAINT ck_percentage CHECK (percentage BETWEEN 0 AND 100)
);

CREATE TABLE student_responses (
  attempt_id NUMBER NOT NULL REFERENCES test_attempts(attempt_id) ON DELETE CASCADE,
  question_id NUMBER NOT NULL REFERENCES questions(question_id),
  selected_option_id NUMBER REFERENCES question_options(option_id),
  is_correct NUMBER(1),
  marks_awarded NUMBER(7,2) DEFAULT 0 NOT NULL,
  is_marked_for_review NUMBER(1) DEFAULT 0 NOT NULL,
  answered_at TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  CONSTRAINT pk_student_responses PRIMARY KEY (attempt_id, question_id),
  CONSTRAINT ck_response_correct CHECK (is_correct IS NULL OR is_correct IN (0,1)),
  CONSTRAINT ck_response_review CHECK (is_marked_for_review IN (0,1))
);

CREATE TABLE audit_logs (
  log_id NUMBER PRIMARY KEY,
  user_id NUMBER REFERENCES users(user_id),
  action VARCHAR2(40) NOT NULL,
  entity VARCHAR2(40) NOT NULL,
  entity_id NUMBER,
  log_timestamp TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
  details VARCHAR2(1000)
);

CREATE OR REPLACE VIEW v_question_bank AS
SELECT q.question_id, c.course_code, q.topic_name, q.question_text,
       q.difficulty_level, q.marks, q.status,
       u.username contributor, r.username reviewer, q.updated_at
FROM questions q
JOIN courses c ON c.course_id=q.course_id
JOIN users u ON u.user_id=q.created_by
LEFT JOIN users r ON r.user_id=q.reviewed_by;

CREATE OR REPLACE VIEW v_test_results AS
SELECT a.attempt_id, t.test_id, t.test_title, c.course_code,
       u.user_id student_id, u.username, a.total_marks_obtained,
       t.total_marks, a.percentage, a.submission_time,
       CASE WHEN a.total_marks_obtained >= t.passing_marks THEN 'PASS' ELSE 'FAIL' END result
FROM test_attempts a
JOIN tests t ON t.test_id=a.test_id
JOIN courses c ON c.course_id=t.course_id
JOIN users u ON u.user_id=a.student_id
WHERE a.is_submitted=1;

CREATE OR REPLACE VIEW v_question_analysis AS
SELECT t.test_id, q.question_id, q.question_text,
       COUNT(a.attempt_id) responses,
       SUM(CASE WHEN a.attempt_id IS NOT NULL AND sr.is_correct=1 THEN 1 ELSE 0 END) correct_count,
       ROUND(100 * SUM(CASE WHEN a.attempt_id IS NOT NULL AND sr.is_correct=1 THEN 1 ELSE 0 END) /
             NULLIF(COUNT(a.attempt_id),0), 2) accuracy_pct
FROM test_questions tq
JOIN tests t ON t.test_id=tq.test_id
JOIN questions q ON q.question_id=tq.question_id
LEFT JOIN student_responses sr ON sr.question_id=q.question_id
LEFT JOIN test_attempts a ON a.attempt_id=sr.attempt_id AND a.test_id=t.test_id
GROUP BY t.test_id, q.question_id, q.question_text;

COMMIT;
