CREATE TABLE IF NOT EXISTS ingest_control_data (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  processed_at_utc DATETIME NOT NULL,
  source_bucket VARCHAR(255) NOT NULL,
  source_key VARCHAR(1024) NOT NULL,
  normalized_key VARCHAR(1024) NOT NULL,
  row_count INT NOT NULL,
  column_count INT NOT NULL,
  columns_json JSON NOT NULL,
  aurora_rows_inserted INT NOT NULL,
  status VARCHAR(50) NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  KEY idx_processed_at_utc (processed_at_utc),
  KEY idx_source_key (source_key(255)),
  KEY idx_status (status)
);
