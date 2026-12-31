# frozen_string_literal: true

require "email/receiver"

RSpec.describe Email::Cleaner do
  def nested_mime_tree(levels)
    body = +"Content-Type: multipart/mixed; boundary=\"hidden0\"\n\n"
    levels.times do |level|
      body << "--hidden#{level}\n"
      if level == levels - 1
        body << "Content-Type: text/plain\n\nhello\n"
      else
        body << "Content-Type: multipart/mixed; boundary=\"hidden#{level + 1}\"\n\n"
      end
    end
    body
  end

  it "removes attachments from raw message" do
    email = email(:attached_txt_file)

    expected_message =
      "Return-Path: <discourse@bar.com>\r\nDate: Sat, 30 Jan 2016 01:10:11 +0100\r\nFrom: Foo Bar <discourse@bar.com>\r\nTo: reply+4f97315cc828096c9cb34c6f1a0d6fe8@bar.com\r\nMessage-ID: <38@foo.bar.mail>\r\nMIME-Version: 1.0\r\nContent-Type: multipart/mixed;\r\n boundary=\"--==_mimepart_56abff5d49749_ddf83fca6d033a28548ad\";\r\n charset=UTF-8\r\nContent-Transfer-Encoding: 7bit\r\n\r\n\r\n----==_mimepart_56abff5d49749_ddf83fca6d033a28548ad\r\nContent-Type: text/plain;\r\n charset=UTF-8\r\nContent-Transfer-Encoding: 7bit\r\n\r\nPlease find some text file attached.\r\n----==_mimepart_56abff5d49749_ddf83fca6d033a28548ad--\r\n"
    expect(described_class.new(email).execute).to eq(expected_message)
  end

  it "truncates message" do
    email = email(:attached_txt_file)
    SiteSetting.raw_email_max_length = 10

    expected_message =
      "Return-Path: <discourse@bar.com>\r\nDate: Sat, 30 Jan 2016 01:10:11 +0100\r\nFrom: Foo Bar <discourse@bar.com>\r\nTo: reply+4f97315cc828096c9cb34c6f1a0d6fe8@bar.com\r\nMessage-ID: <38@foo.bar.mail>\r\nMIME-Version: 1.0\r\nContent-Type: multipart/mixed;\r\n boundary=\"--==_mimepart_56abff5d49749_ddf83fca6d033a28548ad\";\r\n charset=UTF-8\r\nContent-Transfer-Encoding: 7bit\r\n\r\n\r\n----==_mimepart_56abff5d49749_ddf83fca6d033a28548ad\r\nContent-Type: text/plain;\r\n charset=UTF-8\r\nContent-Transfer-Encoding: 7bit\r\n\r\nPlease fin\r\n----==_mimepart_56abff5d49749_ddf83fca6d033a28548ad--\r\n"
    expect(described_class.new(email).execute).to eq(expected_message)
  end

  it "truncates rejected message" do
    email = email(:attached_txt_file)
    SiteSetting.raw_rejected_email_max_length = 10

    expected_message =
      "Return-Path: <discourse@bar.com>\r\nDate: Sat, 30 Jan 2016 01:10:11 +0100\r\nFrom: Foo Bar <discourse@bar.com>\r\nTo: reply+4f97315cc828096c9cb34c6f1a0d6fe8@bar.com\r\nMessage-ID: <38@foo.bar.mail>\r\nMIME-Version: 1.0\r\nContent-Type: multipart/mixed;\r\n boundary=\"--==_mimepart_56abff5d49749_ddf83fca6d033a28548ad\";\r\n charset=UTF-8\r\nContent-Transfer-Encoding: 7bit\r\n\r\n\r\n----==_mimepart_56abff5d49749_ddf83fca6d033a28548ad\r\nContent-Type: text/plain;\r\n charset=UTF-8\r\nContent-Transfer-Encoding: 7bit\r\n\r\nPlease fin\r\n----==_mimepart_56abff5d49749_ddf83fca6d033a28548ad--\r\n"
    expect(described_class.new(email, rejected: true).execute).to eq(expected_message)
  end

  it "does not mangle encoded text bodies" do
    raw = email(:base64_encoded_body)
    email = Mail.new(raw)
    cleaned_email = Mail.new(described_class.new(raw).execute)

    expect(email.parts[0].body.decoded).to eq(cleaned_email.parts[0].body.decoded)
    expect(email.parts[1].body.decoded).to eq(cleaned_email.parts[1].body.decoded)
  end

  it "does not sort message parts" do
    raw = email(:unsorted_parts)
    email = Mail.new(raw)
    cleaned_email = Mail.new(described_class.new(raw).execute)

    expect(email.parts.length).to eq(cleaned_email.parts.length)
    email.parts.length.times do |index|
      next if email.parts[index].multipart?
      expect(email.parts[index].body.decoded.to_s).to eq(
        cleaned_email.parts[index].body.decoded.to_s,
      )
    end
  end

  it "enforces MIME bounds when serialized output expands past limits" do
    deep_tree = nested_mime_tree(Email::Receiver::MAX_MIME_DEPTH + 30)

    [<<~EMAIL, <<~EMAIL, <<~EMAIL].each do |raw|
        From: sender@foo.com
        To: team@bar.com
        Subject: Base64 multipart
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Message-ID: <b64-mp@foo.bar.mail>
        MIME-Version: 1.0
        Content-Type: multipart/mixed; boundary="outer"

        --outer
        Content-Type: multipart/mixed; boundary="hidden0"
        Content-Transfer-Encoding: base64

        #{Base64.encode64(deep_tree)}
        --outer--
      EMAIL
        From: sender@foo.com
        To: team@bar.com
        Subject: Leaf CT mutation
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Message-ID: <leaf-ct@foo.bar.mail>
        MIME-Version: 1.0
        Content-Type: multipart/mixed; boundary="outer"

        --outer
        Content-Type: application/x.y; a-name=a b; y="name=c d; multipart/mixed; boundary=hidden0; q="

        --hidden0
        #{deep_tree}
        --outer--
      EMAIL
        From: sender@foo.com
        To: team@bar.com
        Subject: Preamble expansion
        Date: Fri, 15 Jan 2016 00:12:43 +0100
        Message-ID: <preamble@foo.bar.mail>
        MIME-Version: 1.0
        Content-Type: multipart/mixed; boundary="outer"

         --outer
        #{deep_tree}
        --outer
        Content-Type: text/plain

        hi
        --outer--
      EMAIL
      cleaned = described_class.new(raw).execute
      recleaned = described_class.new(cleaned, rejected: true).execute

      expect {
        Email::Receiver.ensure_shallow_mime_structure!(Mail.new(cleaned))
      }.not_to raise_error
      expect {
        Email::Receiver.ensure_shallow_mime_structure!(Mail.new(recleaned))
      }.not_to raise_error
    end

    fallback_mail = Mail.new(described_class.new(<<~EMAIL).execute)
      From: sender@foo.com
      To: team@bar.com
      Subject: Fallback metadata
      Date: Fri, 15 Jan 2016 00:12:43 +0100
      Message-ID: <fallback-meta@foo.bar.mail>
      MIME-Version: 1.0
      Content-Type: multipart/mixed; boundary="outer"

       --outer
      #{deep_tree}
      --outer
      Content-Type: text/plain

      hi
      --outer--
    EMAIL

    expect(fallback_mail.from).to eq(["sender@foo.com"])
    expect(fallback_mail.subject).to eq("Fallback metadata")
    expect(fallback_mail.message_id).to eq("fallback-meta@foo.bar.mail")
    expect(fallback_mail.mime_type).to eq("text/plain")
    expect(fallback_mail.body.decoded).to eq("")
  end

  it "preserves base64 inline message/rfc822 forwards when decoded size fits the limit" do
    SiteSetting.raw_rejected_email_max_length = 4_000
    forwarded = <<~EMAIL
      From: orig@foo.com
      To: team@bar.com
      Subject: Inner subject
      Date: Fri, 15 Jan 2016 00:12:43 +0100

      #{"a" * 3_300}
    EMAIL
    encoded = Base64.encode64(forwarded)

    raw = <<~EMAIL
      From: sender@foo.com
      To: team@bar.com
      Subject: Forwarded
      Date: Fri, 15 Jan 2016 00:12:43 +0100
      Message-ID: <fwd-b64@foo.bar.mail>
      MIME-Version: 1.0
      Content-Type: multipart/mixed; boundary="outer"

      --outer
      Content-Type: message/rfc822
      Content-Transfer-Encoding: base64

      #{encoded}
      --outer--
    EMAIL

    cleaned = Mail.new(described_class.new(raw, rejected: true).execute)
    inner = Mail.new(cleaned.parts.first.body.decoded)

    expect(inner.subject).to eq("Inner subject")
    expect(inner.body.decoded.strip).to eq("a" * 3_300)
  end

  it "truncates nested leaves in multipart mail without duplicating parts" do
    SiteSetting.raw_email_max_length = 12
    raw = <<~EMAIL
      From: sender@foo.com
      To: team@bar.com
      Subject: Nested multipart
      Date: Fri, 15 Jan 2016 00:12:43 +0100
      MIME-Version: 1.0
      Content-Type: multipart/mixed; boundary="outer"

      --outer
      Content-Type: multipart/alternative; boundary="alt"

      --alt
      Content-Type: text/plain; charset=UTF-8

      Plain text body longer than limit
      --alt
      Content-Type: text/html; charset=UTF-8

      <p>HTML body longer than limit</p>
      --alt--
      --outer--
    EMAIL

    cleaned = Mail.new(described_class.new(raw).execute)

    expect(cleaned.parts.first.parts.length).to eq(2)
    expect(cleaned.text_part.body.decoded).to eq("Plain text b")
    expect(cleaned.html_part.body.decoded).to eq("<p>HTML body")
  end

  it "preserves binary inline parts and multipart/related metadata" do
    payload = [137, 80, 78, 71, 0, 0, 0, 13, 73, 72, 68, 82].pack("C*")
    raw = <<~EMAIL
      From: sender@foo.com
      To: team@bar.com
      Subject: Related inline
      Date: Fri, 15 Jan 2016 00:12:43 +0100
      Message-ID: <related@foo.bar.mail>
      MIME-Version: 1.0
      Content-Type: multipart/related; type="text/html"; start="<main@example.com>"; boundary="rel"

      --rel
      Content-Type: text/html
      Content-ID: <main@example.com>

      <img src="cid:img1">
      --rel
      Content-Type: application/octet-stream
      Content-ID: <img1>
      Content-Transfer-Encoding: base64

      #{Base64.encode64(payload)}
      --rel--
    EMAIL

    cleaned = Mail.new(described_class.new(raw).execute)

    expect(cleaned.content_type_parameters["start"]).to eq("<main@example.com>")
    expect(cleaned.parts[1].body.decoded.bytes).to eq(payload.bytes)
  end
end
