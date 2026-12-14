# frozen_string_literal: true

RSpec.describe UserApiKey::DeviceAuth::Crypto do
  it "accepts SPKI and PKCS#1 RSA public keys and rejects invalid, oversized, private, and multi-block PEMs" do
    rsa = OpenSSL::PKey::RSA.new(2048)
    spki_pem = rsa.public_key.to_pem

    expect(described_class.parse_public_key!(spki_pem)).to be_a(OpenSSL::PKey::RSA)

    pkcs1_body =
      Base64.encode64(
        OpenSSL::ASN1::Sequence.new(
          [OpenSSL::ASN1::Integer.new(rsa.n), OpenSSL::ASN1::Integer.new(rsa.e)],
        ).to_der,
      )
    pkcs1_pem = "-----BEGIN RSA PUBLIC KEY-----\n#{pkcs1_body}-----END RSA PUBLIC KEY-----"
    expect(described_class.parse_public_key!(pkcs1_pem)).to be_a(OpenSSL::PKey::RSA)

    expect { described_class.parse_public_key!(rsa.to_pem) }.to raise_error(
      Discourse::InvalidParameters,
    )
    expect { described_class.parse_public_key!("#{spki_pem}\n#{spki_pem}") }.to raise_error(
      Discourse::InvalidParameters,
    )
    expect {
      described_class.parse_public_key!(
        "-----BEGIN PUBLIC KEY-----\n#{"A" * 5000}\n-----END PUBLIC KEY-----",
      )
    }.to raise_error(Discourse::InvalidParameters)
    expect { described_class.parse_public_key!("\xFF".dup.force_encoding("UTF-8")) }.to raise_error(
      Discourse::InvalidParameters,
    )
  end
end

RSpec.describe DiscourseWebauthn::RegistrationService do
  fab!(:user)

  it "raises MalformedAttestationError on truncated authData and unknown COSE key types" do
    server_session = ServerSession.new("webauthn-unit-#{SecureRandom.hex(4)}")
    session = DiscourseWebauthn.stage_challenge(user, server_session)
    client_data =
      Base64.strict_encode64(
        {
          challenge: Base64.strict_encode64(session.challenge),
          origin: DiscourseWebauthn.origin,
          type: "webauthn.create",
        }.to_json,
      )

    rp_id_hash = Digest::SHA256.digest(DiscourseWebauthn.rp_id)
    short_auth_data = rp_id_hash + "\x41" + ("\x00" * 7)
    truncated_attestation =
      Base64.strict_encode64(CBOR.encode({ "fmt" => "none", "authData" => short_auth_data }))

    service =
      described_class.new(
        user,
        { attestation: truncated_attestation, clientData: client_data, name: "Key" },
        session: server_session,
        factor_type: UserSecurityKey.factor_types[:second_factor],
      )

    expect { service.register_security_key }.to raise_error(
      DiscourseWebauthn::MalformedAttestationError,
    )

    cose_unknown_bytes = CBOR.encode({ 1 => 999 })
    auth_data_with_unknown_cose =
      rp_id_hash + "\x41" + ("\x00" * 4) + ("\x00" * 16) + [4].pack("n") + "abcd" +
        cose_unknown_bytes
    unknown_cose_attestation =
      Base64.strict_encode64(
        CBOR.encode({ "fmt" => "none", "authData" => auth_data_with_unknown_cose }),
      )

    unknown_service =
      described_class.new(
        user,
        { attestation: unknown_cose_attestation, clientData: client_data, name: "Key" },
        session: server_session,
        factor_type: UserSecurityKey.factor_types[:second_factor],
      )

    expect { unknown_service.register_security_key }.to raise_error(
      DiscourseWebauthn::MalformedAttestationError,
    )
  end
end

RSpec.describe FileStore::BaseStore do
  it "preserves only short ASCII alphanumeric extensions in temporary_upload_path" do
    expect(described_class.temporary_upload_path("photo.jpg")).to end_with(".jpg")
    expect(described_class.temporary_upload_path("file.#{"a" * 11}")).not_to include(".")
    expect(described_class.temporary_upload_path("file.jp$g")).not_to include(".")
    expect(described_class.temporary_upload_path("file.a b")).not_to include(".")
  end

  it "bounds Content-Disposition filenames within 1,600 bytes including oversized extensions" do
    header = described_class.content_disposition_for("a.#{"b" * 2000}", disposition: "attachment")
    expect(header.bytesize).to be <= 1600
    expect(header).to start_with("attachment;")
  end
end

RSpec.describe UploadCreator do
  fab!(:user)

  it "truncates stored original_filename to 255 characters while preserving short extensions" do
    file = file_from_fixtures("logo.png")
    long_name = "#{"a" * 300}.png"

    upload = described_class.new(file, long_name).create_for(user.id)

    expect(upload).to be_persisted
    expect(upload.original_filename.length).to eq(255)
    expect(upload.original_filename).to end_with(".png")
  end
end

RSpec.describe UsernameValidator do
  it "rejects inputs exceeding max_input_bytes without calling unicode_normalize" do
    oversized = "a" * (described_class.max_input_bytes + 1)
    oversized.expects(:unicode_normalize).never

    validator = described_class.new(oversized)
    expect(validator.valid_format?).to eq(false)
    expect(validator.errors).to be_present
  end
end
