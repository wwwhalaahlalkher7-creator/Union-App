-- Stable insertion order for public chat. Timestamps have one-second precision,
-- so ordering by timestamp plus random UUID could reorder a sender's rapid posts.
ALTER TABLE public_chat_messages ADD COLUMN sequence INTEGER;

WITH ranked_messages AS (
  SELECT id, ROW_NUMBER() OVER (ORDER BY created_at ASC, id ASC) AS assigned_sequence
  FROM public_chat_messages
)
UPDATE public_chat_messages
SET sequence = (
  SELECT assigned_sequence FROM ranked_messages
  WHERE ranked_messages.id = public_chat_messages.id
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_public_chat_sequence
  ON public_chat_messages(sequence);

CREATE INDEX IF NOT EXISTS idx_public_chat_visible_sequence
  ON public_chat_messages(status, sequence DESC);
