-- v1 schema. Runs once, by Job migrate-v1.
CREATE TABLE schema_version (
  version INT NOT NULL
);
CREATE TABLE notes (
  id         INT AUTO_INCREMENT PRIMARY KEY,
  author     VARCHAR(64) NOT NULL,
  body       TEXT        NOT NULL,
  created_at TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO schema_version (version) VALUES (1);
