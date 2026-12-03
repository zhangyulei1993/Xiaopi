-- Web administrator subjects include the account name and session version.
ALTER TABLE properties MODIFY COLUMN owner_id VARCHAR(128) NOT NULL;
