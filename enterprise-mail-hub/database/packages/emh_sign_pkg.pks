CREATE OR REPLACE PACKAGE emh_sign_pkg AUTHID DEFINER AS
  ------------------------------------------------------------------------------
  -- EMH - digital signatures on messages, their attachments and their metadata.
  --
  -- A signature covers a manifest: canonical JSON of the message metadata (reference
  -- number, sender, recipients, classification, category, priority, project, operation,
  -- sent date), a SHA-256 of the message text, and the role, name, type, size and
  -- SHA-256 of every attachment (recomputed from the stored file, not copied).
  --
  -- SEAL signatures are HMAC-SHA256 made by EMH with the active key in EMH_SIGN_KEYS
  -- over the manifest hash, the signer, the reason and the time. They prove that the
  -- message, its files and its metadata are unchanged since a named user signed in EMH.
  -- PKI signatures (personal certificates) use the same table and manifest; see
  -- EMH_SIGNATURES.SIG_TYPE.
  ------------------------------------------------------------------------------
  c_valid    CONSTANT VARCHAR2(10) := 'VALID';     -- nothing changed since signing
  c_changed  CONSTANT VARCHAR2(10) := 'CHANGED';   -- message, a file or the metadata changed
  c_tampered CONSTANT VARCHAR2(10) := 'TAMPERED';  -- the signature record itself was altered
  c_unverified CONSTANT VARCHAR2(10) := 'UNVERIFIED'; -- PKI signature: no certificate verifier configured yet

  -- Canonical manifest of the message as it is now (JSON, stable key and row order).
  FUNCTION manifest (p_message_id IN emh_messages.message_id%TYPE) RETURN CLOB;

  -- Signs a sent message as the signed-in user. The reason follows from the user's part:
  -- sender -> AUTHOR, approver who approved it -> APPROVAL, recipient -> RECEIPT.
  -- Raises c_err_not_allowed if the user has no part in the message, c_err_invalid_state
  -- if it is not sent, c_err_validation if the user already signed it.
  -- Y when the signed-in user has a part in this sent message and has not signed it in that part yet.
  FUNCTION can_sign (p_message_id IN emh_messages.message_id%TYPE) RETURN VARCHAR2;

  FUNCTION sign (p_message_id IN emh_messages.message_id%TYPE) RETURN emh_signatures.signature_id%TYPE;

  -- Called when a message is released: seals it as its sender if the sender asked to
  -- (EMH_MESSAGES.SIGN_ON_SEND = 'Y'), dated with the message's sent date. Does nothing otherwise.
  PROCEDURE seal_on_release (p_message_id IN emh_messages.message_id%TYPE);

  -- VALID, CHANGED or TAMPERED; p_detail says what changed (text, which file, metadata).
  FUNCTION verify (
    p_signature_id IN  emh_signatures.signature_id%TYPE,
    p_detail       OUT VARCHAR2
  ) RETURN VARCHAR2;

  -- Same, for SQL (reports, the signature panel). Does not write the audit trail.
  FUNCTION verify_status (p_signature_id IN emh_signatures.signature_id%TYPE) RETURN VARCHAR2;
  FUNCTION verify_detail (p_signature_id IN emh_signatures.signature_id%TYPE) RETURN VARCHAR2;

  -- Verifies every signature of a message and writes SIGNATURE_VERIFIED or SIGNATURE_BROKEN
  -- to the audit trail. Returns VALID when all are valid, otherwise the first problem found;
  -- NONE when the message has no signature.
  FUNCTION verify_message (p_message_id IN emh_messages.message_id%TYPE) RETURN VARCHAR2;

  -- Was this attachment covered by a signature, and is it still the same file?
  -- SIGNED (same file), CHANGED (file differs from what was signed) or NONE.
  FUNCTION attachment_status (p_attachment_id IN emh_attachments.attachment_id%TYPE) RETURN VARCHAR2;

  -- Retires the active key and creates a new one (old signatures stay verifiable).
  PROCEDURE rotate_key;
END emh_sign_pkg;
/
