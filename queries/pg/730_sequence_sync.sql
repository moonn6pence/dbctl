-- title: 템플릿 · 시퀀스 값을 테이블 최대값에 맞추기 (데이터 이관 후)
-- param: sequence 스키마.시퀀스
-- param: table    스키마.테이블
-- param: column   시퀀스를 쓰는 컬럼
-- 다음 nextval() 이 max(column) + 1 을 돌려주도록 맞춤
SELECT setval({{sequence:str}}, coalesce((SELECT max({{column}}) FROM {{table}}), 0) + 1, false);
