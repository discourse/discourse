# frozen_string_literal: true

RSpec.describe RagDocumentSource do
  fab!(:agent, :ai_agent)

  before { enable_current_plugin }

  it "defaults the refresh interval to 24 hours" do
    source = described_class.create!(target: agent, url: "https://example.com/guide")

    expect(source.refresh_interval_hours).to eq(24)
  end

  it "normalizes URLs and queues the initial refresh" do
    expect {
      source =
        described_class.create!(
          target: agent,
          url: "https://example.com/guide#installation",
          refresh_interval_hours: 12,
        )

      expect(source.url).to eq("https://example.com/guide")
    }.to change(Jobs::RefreshRagDocumentSource.jobs, :size).by(1)
  end

  it "only accepts HTTP URLs that FinalDestination allows, without embedded credentials" do
    invalid_urls = %w[
      file:///etc/passwd
      https://user:password@example.com/private
      https://example.com:8443/guide
      https://1.2.3.4/guide
    ]

    accepted = invalid_urls.select { |url| described_class.new(target: agent, url: url).valid? }

    expect(accepted).to be_empty
  end

  describe "#promote_pending_upload!" do
    fab!(:embedding_definition)

    before do
      SiteSetting.ai_embeddings_selected_model = embedding_definition.id
      SiteSetting.ai_embeddings_enabled = true
    end

    def index_fragment(upload)
      fragment = Fabricate(:rag_document_fragment, target: agent, upload:)
      DiscourseAi::Embeddings::Schema.for(RagDocumentFragment).store(
        fragment,
        [0.1] * embedding_definition.dimensions,
        "digest",
      )
    end

    it "keeps the replacement pending if a chunk setting change invalidated its embeddings" do
      old_upload = Fabricate(:upload)
      pending_upload = Fabricate(:upload)
      source =
        described_class.create!(
          target: agent,
          url: "https://example.com/docs",
          upload: old_upload,
          pending_upload: pending_upload,
        )
      UploadReference.ensure_exist!(target: agent, upload_ids: [old_upload.id])
      index_fragment(pending_upload)

      agent.update!(rag_chunk_tokens: agent.rag_chunk_tokens + 1)
      source.promote_pending_upload!(pending_upload)

      expect(source.reload).to have_attributes(
        upload_id: old_upload.id,
        pending_upload_id: pending_upload.id,
      )
      expect(agent.uploads).to contain_exactly(old_upload)
    end

    it "references the promoted upload without dropping the target's other uploads" do
      manual_upload = Fabricate(:upload)
      old_upload = Fabricate(:upload)
      pending_upload = Fabricate(:upload)
      UploadReference.ensure_exist!(target: agent, upload_ids: [manual_upload.id, old_upload.id])
      manual_fragment = Fabricate(:rag_document_fragment, target: agent, upload: manual_upload)
      old_fragment = Fabricate(:rag_document_fragment, target: agent, upload: old_upload)
      source =
        described_class.create!(
          target: agent,
          url: "https://example.com/docs",
          upload: old_upload,
          pending_upload: pending_upload,
        )

      index_fragment(pending_upload)
      source.promote_pending_upload!(pending_upload)

      expect(source.reload).to have_attributes(upload_id: pending_upload.id, pending_upload_id: nil)
      expect(UploadReference.where(target: agent).pluck(:upload_id)).to contain_exactly(
        manual_upload.id,
        pending_upload.id,
      )
      expect(RagDocumentFragment.exists?(manual_fragment.id)).to eq(true)
      expect(RagDocumentFragment.exists?(old_fragment.id)).to eq(false)
    end
  end

  it "removes active and pending indexed content when the source is deleted" do
    upload = Fabricate(:upload)
    pending_upload = Fabricate(:upload)
    source =
      described_class.create!(
        target: agent,
        url: "https://example.com/docs",
        upload: upload,
        pending_upload: pending_upload,
      )
    fragment = Fabricate(:rag_document_fragment, target: agent, upload: upload)
    pending_fragment = Fabricate(:rag_document_fragment, target: agent, upload: pending_upload)
    UploadReference.ensure_exist!(target: agent, upload_ids: [upload.id, pending_upload.id])

    source.destroy!

    expect(RagDocumentFragment.exists?(fragment.id)).to eq(false)
    expect(RagDocumentFragment.exists?(pending_fragment.id)).to eq(false)
    expect(UploadReference.exists?(target: agent, upload_id: [upload.id, pending_upload.id])).to eq(
      false,
    )
  end
end
