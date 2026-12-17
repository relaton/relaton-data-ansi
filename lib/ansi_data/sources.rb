# frozen_string_literal: true

module AnsiData
  # Official source documents and their provenance metadata.
  module Sources
    SHARE_ROOT = "https://share.ansi.org/Shared%20Documents/Standards%20Activities/" \
                 "American%20National%20Standards/Approved%20and%20Proposed%20ANS%20Lists"
    APPROVED_URL = "#{SHARE_ROOT}/Approved%20ANS.pdf"
    PROPOSED_URL = "#{SHARE_ROOT}/Proposed%20ANS.pdf"
    POW_URL = "https://x9.org/wp-content/uploads/2026/01/POW-2025-V4.pdf"
    X962_WEBSTORE_ARCHIVE = "https://web.archive.org/web/20190208000221/" \
                            "https://webstore.ansi.org/Standards/ASCX9/ANSIX9622005"
    X9142_PRESS_RELEASE = "https://x9.org/wp-content/uploads/2020/10/" \
                          "X9-142-Public-Key-Cryptography-ASC-X9-Press-Release.pdf"
    USAGE_NOTE = "Bibliographic metadata extracted from ANSI / ASC X9 public " \
                 "catalogue lists; no abstract or full document text is reproduced. " \
                 "Standards remain copyrighted by their publishers."
  end
end
