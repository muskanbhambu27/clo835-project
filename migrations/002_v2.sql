-- !!! BROKEN BY DESIGN - DO NOT FIX THIS FILE. The fix is operational (restore from backup). !!!
-- Intent: rename notes.body -> notes.content.
-- Bug:    only rows with id <= 10 are copied, then the old column is dropped.
-- Result: schema_version = 2, app v2 is healthy, but every note with id > 10 has NULL content.
-- Note:   MySQL DDL (ALTER TABLE) auto-commits, so there is NO rollback if this stops half way.

ALTER TABLE notes ADD COLUMN content TEXT NULL;

UPDATE notes SET content = body WHERE id <= 10;      -- the "partial copy" bug

-- Demo window: gives you time to "kubectl delete pod" the Job pod mid-migration (twist b).
SELECT SLEEP(30);

ALTER TABLE notes DROP COLUMN body;                  -- point of no return

UPDATE schema_version SET version = 2;
