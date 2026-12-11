-- Every refresh token a device has already rotated away, since its last login.
-- previous_refresh_hash only remembers the last one: a token stolen two rotations ago
-- was then just "unknown". Here any of them, replayed, signs the device out.
CREATE TABLE refresh_history (
    hash        CHAR(64)     NOT NULL PRIMARY KEY,
    device_id   UUID         NOT NULL,
    retired_at  DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    KEY idx_refresh_history_device (device_id, retired_at),
    CONSTRAINT fk_refresh_history_device FOREIGN KEY (device_id) REFERENCES devices(id) ON DELETE CASCADE
);
