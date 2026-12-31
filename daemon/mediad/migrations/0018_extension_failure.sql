-- Why an extension last failed (#472): the reason a client says in plain words, a detail for the
-- developer, and when. All three are NULL until its first failure; they stay once it runs again.
ALTER TABLE extension ADD COLUMN failure_reason TEXT CHECK (failure_reason IN (
    'cannot_start', 'crashed', 'no_answer', 'invalid_messages', 'too_much_memory', 'too_much_cpu'
));
ALTER TABLE extension ADD COLUMN failure_detail TEXT;
ALTER TABLE extension ADD COLUMN failed_at TEXT;
