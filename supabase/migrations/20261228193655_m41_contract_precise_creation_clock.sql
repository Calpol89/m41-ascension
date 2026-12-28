alter table m41_private.contract_runs alter column created_at set default clock_timestamp();
alter table m41_private.contract_runs alter column updated_at set default clock_timestamp();
