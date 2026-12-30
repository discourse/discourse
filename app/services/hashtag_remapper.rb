# frozen_string_literal: true

class HashtagRemapper
  def self.stores
    [
      PostStore,
      PostLocalizationStore,
      UserProfileStore,
      GroupStore,
      TagDescriptionStore,
      TagLocalizationStore,
      SiteSettingLocalizationStore,
    ] | DiscoursePluginRegistry.hashtag_content_stores.to_a
  end

  def self.enqueue(remaps)
    usable = Array(remaps).reject { |remap| remap[:old_ref].blank? }
    return if usable.blank?

    DB.after_commit { Jobs.enqueue(:remap_hashtag, remaps: usable) }
  end

  def self.remap!(remaps)
    new(remaps).remap!
  end

  def initialize(remaps)
    @old_refs =
      Array(remaps)
        .filter_map do |entry|
          next if !entry.is_a?(Hash)

          entry = entry.symbolize_keys
          id = Integer(entry[:id].to_s, 10, exception: false)
          next if entry[:type].blank? || id.nil? || !HashtagRewriter.usable_ref?(entry[:old_ref])

          [[entry[:type].to_s, id], entry[:old_ref].to_s]
        end
        .to_h
    @new_refs = {}
  end

  def remap!
    return {} if old_refs.empty? || (old_refs.one? && new_ref_for(old_refs.keys.first).nil?)

    self
      .class
      .stores
      .to_h { |store| [store.key, remap_store(store)] }
      .reject { |_, counts| counts.empty? }
  end

  private

  attr_reader :old_refs

  def candidate_refs
    @candidate_refs ||=
      old_refs
        .values
        .group_by { |ref| ref.partition(":").first.downcase }
        .map { |prefix, refs| refs.one? ? refs.first : prefix }
  end

  def remap_store(store)
    counts = Hash.new(0)

    store
      .candidates(candidate_refs)
      .find_each do |record|
        counts[:scanned] += 1
        counts[:rewritten] += 1 if rewrite_record(store, record)
      rescue => error
        counts[:failed] += 1
        Discourse.warn_exception(
          error,
          message: "Failed to remap hashtags in #{store.key} #{record.id}",
        )
      end

    counts
  end

  def rewrite_record(store, record)
    raw = store.raw(record)
    return false if raw.blank?

    cooked = store.cooked(record)
    owners = proven_owners(cooked)
    return false if owners.empty?

    options = store.cook_options(record)
    cooked_cache = {}

    new_raw =
      HashtagRewriter
        .new(raw, options)
        .rewrite do |ref|
          owner = owners[normalize_ref(ref)]
          replacement_for(ref:, owner:, options:, cooked_cache:) if owner
        end

    return false if new_raw == raw

    record.reload
    return false if store.raw(record) != raw || store.cooked(record) != cooked

    store.write!(record, new_raw)
    true
  end

  def proven_owners(cooked)
    return {} if cooked.blank?

    claims = Hash.new { |hash, ref| hash[ref] = Set.new }

    PrettyText
      .extract_hashtags(cooked, include_raw: true)
      .each do |hashtag|
        ref = normalize_ref(hashtag[:ref])
        next if ref.nil?

        type = hashtag[:type]
        id = Integer(hashtag[:id], 10, exception: false)
        owner = type.present? && id ? [type, id] : nil

        claims[ref] << owner
        claims["#{ref.delete_suffix("::#{type}")}::#{type}"] << owner if owner
      end

    claims.each_with_object({}) do |(ref, ref_owners), proven|
      next if ref_owners.size != 1

      owner = ref_owners.first
      next if owner.nil?

      old_ref = normalize_ref(old_refs[owner])
      next if old_ref.nil?

      proven[ref] = owner if ref == old_ref || ref == "#{old_ref}::#{owner.first}"
    end
  end

  def replacement_for(ref:, owner:, options:, cooked_cache:)
    new_ref = new_ref_for(owner)
    return if new_ref.nil?

    type = owner.first
    suffixed_ref = "#{new_ref}::#{type}"

    if !ref.end_with?("::#{type}")
      found = cooked_owner(ref: new_ref, options:, cooked_cache:)
      return new_ref if found == owner
      return if found.nil?
    end

    suffixed_ref if cooked_owner(ref: suffixed_ref, options:, cooked_cache:) == owner
  end

  def cooked_owner(ref:, options:, cooked_cache:)
    cooked_cache.fetch(ref) do
      anchor = PrettyText.extract_hashtags(PrettyText.cook("##{ref}", options)).first
      cooked_cache[ref] = if anchor && anchor[:type].present? && anchor[:id].present?
        [anchor[:type], anchor[:id].to_i]
      end
    end
  end

  def new_ref_for(owner)
    @new_refs.fetch(owner) do
      type, id = owner
      candidate = HashtagAutocompleteService.ref_for(type, id)
      valid =
        candidate.present? && normalize_ref(candidate) != normalize_ref(old_refs[owner]) &&
          HashtagRewriter.usable_ref?(candidate)

      @new_refs[owner] = valid ? candidate : nil
    end
  end

  def normalize_ref(ref)
    return if ref.blank? || !ref.valid_encoding?

    base, sep, suffix = ref.partition("::")
    "#{base.downcase}#{sep}#{suffix}"
  end
end
