# frozen_string_literal: true

class TagsController < ::ApplicationController
  include TopicListResponder
  include TopicQueryParams

  MAX_CSV_ROWS = 5_000

  before_action :ensure_tags_enabled

  def self.show_methods
    Discourse.anonymous_filters.map { |f| :"show_#{f}" }
  end

  requires_login except: [:index, :show, :tag_feed, :search, :info, *show_methods]

  skip_before_action :check_xhr, only: [:tag_feed, :show, :index, *show_methods]

  before_action :set_category,
                except: %i[
                  index
                  update
                  destroy
                  tag_feed
                  search
                  notifications
                  update_notifications
                  personal_messages
                  info
                  list
                  settings
                  update_settings
                ]

  before_action :fetch_tag,
                only: %i[
                  info
                  update
                  destroy
                  tag_feed
                  notifications
                  update_notifications
                  create_synonyms
                  destroy_synonym
                ]

  # A block: redeclaring `add_noindex_header` by name would replace the
  # inherited callback, dropping the site-wide noindex on index and show.
  after_action(except: %i[index show]) { add_noindex_header }

  def index
    @description_meta = I18n.t("tags.title")
    @title = @description_meta

    preload_localizations = SiteSetting.content_localization_enabled
    base_tags_includes = preload_localizations ? { base_tags: :localizations } : :base_tags

    if SiteSetting.tags_listed_by_group
      ungrouped_tags =
        Tag.browsable(guardian).where("tags.id NOT IN (SELECT tag_id FROM tag_group_memberships)")
      ungrouped_tags = ungrouped_tags.used_tags_in_regular_topics(guardian) unless show_all_tags?
      ungrouped_tags = ungrouped_tags.order(:id)
      ungrouped_tags = ungrouped_tags.includes(:localizations) if preload_localizations

      tag_groups = TagGroup.visible(guardian).order("name ASC").includes(base_tags_includes).to_a

      grouped_tag_counts =
        tag_counts_json_per_owner(tag_groups).map do |tag_group, group_tags|
          { id: tag_group.id, name: tag_group.name, tags: group_tags.sort_by { |tag| tag[:id] } }
        end

      @tags = self.class.tag_counts_json(ungrouped_tags, guardian)
      @extras = { tag_groups: grouped_tag_counts }
    else
      tags = Tag.browsable(guardian)
      tags = tags.used_tags_in_regular_topics(guardian) unless show_all_tags?
      tags = tags.order(:id)
      tags = tags.includes(:localizations) if preload_localizations

      categories =
        Category
          .where(
            "id IN (SELECT category_id FROM category_tags WHERE category_id IN (?))",
            guardian.allowed_category_ids,
          )
          .includes(base_tags_includes)
          .order(:id)
          .to_a

      category_tag_counts =
        tag_counts_json_per_owner(categories).filter_map do |category, category_tags|
          { id: category.id, tags: category_tags } if category_tags.present?
        end

      @tags = self.class.tag_counts_json(tags, guardian)
      @extras = { categories: category_tag_counts }
    end

    respond_to do |format|
      format.html { render :index }

      format.json { render json: { tags: @tags, extras: @extras } }
      format.md { render_markdown(MarkdownEndpoint::DirectoryRenderer.new.tags(@tags, @extras)) }
    end
  end

  LIST_LIMIT = 51

  def list
    offset = params[:offset].to_i || 0
    only_tags = params[:only_tags]

    tags = only_tags.present? ? Tag.visible(guardian) : Tag.browsable(guardian)
    tags = tags.without_pm_only_tags(guardian) unless show_all_tags?

    load_more_query_params = { offset: offset + 1 }

    if filter = params[:filter]
      tags = tags.where("LOWER(tags.name) ILIKE ?", "%#{filter.downcase}%")
      load_more_query_params[:filter] = filter
    end

    if only_tags
      tags = tags.where("LOWER(tags.name) IN (?)", only_tags.split(",").map(&:downcase))
      load_more_query_params[:only_tags] = only_tags
    end

    if exclude_tags = params[:exclude_tags]
      tags = tags.where("LOWER(tags.name) NOT IN (?)", exclude_tags.split(",").map(&:downcase))
      load_more_query_params[:exclude_tags] = exclude_tags
    end

    tags_count = tags.count
    tags = tags.order("LOWER(tags.name) ASC").limit(LIST_LIMIT).offset(offset * LIST_LIMIT)
    tags = tags.includes(:localizations) if SiteSetting.content_localization_enabled

    load_more_url = URI("/tags/list.json")
    load_more_url.query = URI.encode_www_form(load_more_query_params)

    render_serialized(
      tags,
      TagSerializer,
      root: "list_tags",
      meta: {
        total_rows_list_tags: tags_count,
        load_more_list_tags: load_more_url.to_s,
      },
    )
  end

  Discourse.filters.each do |filter|
    define_method("show_#{filter}") do
      fetch_tag(raise_not_found: false)
      raise Discourse::NotFound if params[:tag_id].present? && @tag.blank?

      if @tag
        if @tag.target_tag_id.present? && @tag.target_tag_id != @tag.id
          return redirect_to_correct_tag(@tag.target_tag, filter: filter == :latest ? nil : filter)
        end

        if should_redirect_tag?(@tag)
          return redirect_to_correct_tag(@tag, filter: filter == :latest ? nil : filter)
        end
      end

      @tag_name = @tag&.name || params[:tag_name]&.force_encoding("UTF-8")
      @additional_tags =
        params[:additional_tag_names].to_s.split("/").map { |t| t.force_encoding("UTF-8") }

      if @additional_tags.present?
        additional_tags_trimmed = @additional_tags.dup
        additional_tags_trimmed.delete(@tag_name)
        additional_tags_trimmed = additional_tags_trimmed&.uniq

        if additional_tags_trimmed != @additional_tags
          if additional_tags_trimmed.present?
            params[:additional_tag_names] = additional_tags_trimmed&.join("/")
          else
            params[:additional_tag_names] = nil
          end

          return redirect_to url_for(params.to_unsafe_hash)
        end
      end

      list_opts = build_topic_list_options
      @list = nil

      if filter == :top
        period = params[:period] || SiteSetting.top_page_default_timeframe.to_sym
        TopTopic.validate_period(period)

        @list = build_topic_query(list_opts).public_send("list_top_for", period)
        @list.for_period = period
      else
        @list = build_topic_query(list_opts).public_send("list_#{filter}")
      end

      @list.more_topics_url = construct_url_with(:next, list_opts)
      @list.prev_topics_url = construct_url_with(:prev, list_opts)
      @rss = "tag"
      @rss_description = "tag"
      @rss_link = "#{@tag.full_url}.rss" if @tag

      @title = I18n.t("rss_by_tag", tag: tag_params.join(" & "))
      description = @tag.description if @tag&.visible_in_accessible_categories?(guardian)
      @description_meta = description || @title

      canonical_params = params.slice(:category_slug_path_with_id, :tag_slug, :tag_id)
      canonical_method = url_method(canonical_params)
      canonical_list_url(
        public_send(
          canonical_method,
          *canonical_params.values.map { |t| t.force_encoding("UTF-8") },
        ),
      )

      if @list.topics.size == 0 && @tag_name != "none" && !Tag.where_name(@tag_name).exists?
        raise Discourse::NotFound.new("tag not found", check_permalinks: true)
      else
        respond_with_list(@list)
      end
    end
  end

  def show
    show_latest
  end

  def info
    render_serialized(@tag, DetailedTagSerializer, rest_serializer: true, root: :tag_info)
  end

  def settings
    includes = %i[tag_groups synonyms]
    includes << :localizations if SiteSetting.content_localization_enabled
    tag = Tag.includes(includes).find_by(id: params[:tag_id])
    raise Discourse::NotFound unless tag && guardian.can_edit_tag?(tag)

    render_serialized(tag, TagSettingsSerializer, rest_serializer: true, root: :tag_settings)
  end

  def update_settings
    tag = Tag.find_by(id: params[:tag_id])
    raise Discourse::NotFound unless tag && guardian.can_edit_tag?(tag)

    updater_params =
      params.require(:tag_settings).permit(
        :name,
        :locale,
        :slug,
        :description,
        removed_synonym_ids: [],
        new_synonyms: [:id],
        localizations: %i[locale name description],
      )

    updater = TagSettingsUpdater.new(tag, current_user)

    if updater.update(updater_params)
      render_serialized(
        updater.updated_tag,
        TagSettingsSerializer,
        rest_serializer: true,
        root: :tag_settings,
      )
    else
      render_json_error updater.errors
    end
  end

  def update
    if params[:tag][:id]
      warning =
        "Updating a tag name by `id` attribute is unsupported. Use the `name` attribute instead."
      Discourse.deprecate(warning, since: "2025.12.0-latest", drop_from: "2026.2.0-latest")
      return render_json_error(warning)
    end

    new_tag = params[:tag]
    new_tag_name = new_tag[:name]
    new_tag_description = new_tag[:description]

    guardian.ensure_can_edit_tag!(@tag)

    previous_tag_name = @tag.name
    @tag.name = DiscourseTagging.clean_tag(new_tag_name) if new_tag_name.present?
    @tag.description = new_tag_description if new_tag.has_key?(:description)

    if @tag.save
      if @tag.name != previous_tag_name
        StaffActionLogger.new(current_user).log_custom(
          "renamed_tag",
          previous_value: previous_tag_name,
          new_value: @tag.name,
        )
      end
      render json: {
               tag: {
                 id: @tag.id,
                 name: @tag.name,
                 slug: @tag.slug,
                 description: @tag.description,
               },
             }
    else
      render_json_error @tag.errors.full_messages
    end
  end

  def upload
    require "csv"

    guardian.ensure_can_admin_tags!

    file = params[:file] || params[:files].first

    hijack do
      rows = 0

      Tag.transaction do
        CSV.foreach(file.tempfile) do |row|
          rows += 1

          if rows > MAX_CSV_ROWS
            raise Discourse::InvalidParameters.new(
                    I18n.t("tags.upload_too_many_rows", count: MAX_CSV_ROWS),
                  )
          end

          if row.length > 2
            raise Discourse::InvalidParameters.new(I18n.t("tags.upload_row_too_long"))
          end

          tag_name = DiscourseTagging.clean_tag(row[0])
          tag_group_name = row[1] || nil

          tag = Tag.find_by_name(tag_name) || Tag.create!(name: tag_name)

          if tag_group_name
            tag_group =
              TagGroup.find_by_name_insensitive(tag_group_name) ||
                TagGroup.create!(name: tag_group_name)
            tag.tag_groups << tag_group if tag.tag_groups.exclude?(tag_group)
          end
        end
      end
      render json: success_json
    rescue Discourse::InvalidParameters => e
      render json: failed_json.merge(errors: [e.message]), status: :unprocessable_entity
    end
  end

  def bulk_create
    Tags::BulkCreate.call(guardian: guardian, params: params.permit(tag_names: [])) do
      on_success { |results:| render json: results }
      on_failed_policy(:can_admin_tags) { raise Discourse::InvalidAccess }
      on_failed_contract do |contract|
        render_json_error(contract.errors.full_messages.first, status: :unprocessable_entity)
      end
    end
  end

  def list_unused
    guardian.ensure_can_admin_tags!
    render json: { tags: deletable_unused_tags.pluck(:name) }
  end

  def destroy_unused
    guardian.ensure_can_admin_tags!
    tags = deletable_unused_tags
    StaffActionLogger.new(current_user).log_custom("deleted_unused_tags", tags: tags.pluck(:name))
    tags.destroy_all
    render json: success_json
  end

  def destroy
    guardian.ensure_can_delete_tag!(@tag)

    tag_name = @tag.name
    TopicCustomField.transaction do
      @tag.destroy
      StaffActionLogger.new(current_user).log_custom("deleted_tag", subject: tag_name)
    end
    render json: success_json
  end

  def tag_feed
    discourse_expires_in 1.minute

    @link = @tag.full_url
    @description = I18n.t("rss_by_tag", tag: @tag.name)
    @title = "#{SiteSetting.title} - #{@description}"
    @atom_link = "#{@tag.full_url}.rss"

    query = TopicQuery.new(current_user, tags: [@tag.name])
    latest_results = query.latest_results
    @topic_list = query.create_list(:by_tag, {}, latest_results)

    render "list/list", formats: [:rss]
  end

  def search
    if params[:selected_tags].present?
      Discourse.deprecate(
        "selected_tags param is deprecated, use selected_tag_ids instead",
        since: "2026.01",
        drop_from: "2026.07",
      )
    end

    Tags::Search.call(service_params) do
      on_success do |tags:, forbidden:, forbidden_message:, forbidden_names:, required_tag_group:, remaining_required_tag_count:|
        json_response = { results: tags }
        json_response[:forbidden] = forbidden if forbidden
        json_response[:forbidden_names] = forbidden_names if forbidden_names
        json_response[:forbidden_message] = forbidden_message if forbidden_message
        if required_tag_group
          json_response[:required_tag_group] = required_tag_group.merge(
            remaining_count: remaining_required_tag_count,
          )
        end
        render json: json_response
      end
      on_failed_contract do |contract|
        render json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request
      end
      on_failure { render json: failed_json, status: :unprocessable_entity }
    end
  end

  def notifications
    if should_redirect_tag?(@tag)
      url = "#{@tag.url}/notifications"
      url += ".json" if request.format.json?
      return redirect_to url, status: :moved_permanently
    end

    level =
      @tag.tag_users.where(user: current_user).first.try(:notification_level) ||
        TagUser.notification_levels[:regular]
    render json: {
             tag_notification: {
               id: @tag.id,
               name: @tag.name,
               notification_level: level.to_i,
             },
           }
  end

  def update_notifications
    level = params[:tag_notification][:notification_level].to_i
    TagUser.change(current_user.id, @tag.id, level)
    render_serialized(current_user, UserTagNotificationsSerializer, root: false)
  end

  def personal_messages
    guardian.ensure_can_tag_pms!
    allowed_user = fetch_user_from_params
    raise Discourse::NotFound if allowed_user.blank?
    raise Discourse::NotFound if current_user.id != allowed_user.id && !@guardian.is_admin?
    pm_tags = Tag.pm_tags(guardian: guardian, allowed_user: allowed_user)

    render json: { tags: pm_tags }
  end

  def create_synonyms
    guardian.ensure_can_edit_tag!(@tag)

    # frontend uses form data
    tags_param = params[:tags].try(:values) || params[:tags]
    synonym_tag_ids = tags_param&.filter_map { |t| t[:id]&.to_i } || []
    new_synonym_names = tags_param&.select { |t| t[:id].blank? }&.filter_map { |t| t[:name] } || []

    if params[:synonyms].present? && tags_param.blank?
      Discourse.deprecate(
        "the synonyms param is deprecated, use tags array instead",
        since: "2026.01",
        drop_from: "2026.07",
      )
      new_synonym_names = params[:synonyms]
    end

    new_synonym_names =
      DiscourseTagging.tags_for_saving(new_synonym_names, Guardian.new(Discourse.system_user)) || []
    synonyms = Tag.where(id: synonym_tag_ids).or(Tag.where_name(new_synonym_names))
    synonym_tag_ids = DiscourseTagging.editable_synonym_ids(synonyms, guardian)
    new_synonym_names -= synonyms.map(&:name)
    existing_names = synonyms.pluck("lower(tags.name)")
    new_synonym_names = new_synonym_names.reject { |name| existing_names.include?(name.downcase) }

    value = DiscourseTagging.add_or_create_synonyms(@tag, synonym_tag_ids:, new_synonym_names:)
    if value.is_a?(Hash)
      render json: failed_json.merge(failed_tags: value)
    else
      render json: success_json
    end
  end

  def destroy_synonym
    synonym = Tag.find_by(id: params[:synonym_id])
    raise Discourse::NotFound unless synonym

    guardian.ensure_can_edit_tag!(synonym)

    if synonym.target_tag == @tag
      synonym.update!(target_tag: nil)
      render json: success_json
    else
      render json: failed_json, status: :bad_request
    end
  end

  private

  def deletable_unused_tags
    DiscourseTagging.filter_visible_in_accessible_categories(Tag.unused, guardian)
  end

  def show_all_tags?
    guardian.can_admin_tags? && guardian.is_admin?
  end

  def without_pm_only_tags(tags)
    return tags if show_all_tags?
    DiscourseTagging.without_pm_only_tags(tags, guardian)
  end

  def tag_counts_json_per_owner(owners)
    visible_tag_ids = DiscourseTagging.visible_tag_ids(owners.flat_map(&:base_tags), guardian)

    owners.map do |owner|
      tags = owner.base_tags.select { |tag| visible_tag_ids.include?(tag.id) }
      [owner, self.class.tag_counts_json(without_pm_only_tags(tags), guardian)]
    end
  end

  def fetch_tag(raise_not_found: true)
    if params[:tag_id].present?
      # Try finding by ID first
      @tag = Tag.find_by(id: params[:tag_id])
      @tag = nil if @tag && !@tag.visible_in_accessible_categories?(guardian)

      # For numeric tag names on legacy routes, fallback to finding by name
      if !@tag
        @tag = Tag.find_by_name(params[:tag_id])
        # Track that we found the tag by name, not ID, to avoid redirecting
        @tag_found_by_name = true if @tag
      end
    elsif params[:tag_name].present?
      @tag = Tag.find_by_name(params[:tag_name].force_encoding("UTF-8"))
    end

    raise Discourse::NotFound if @tag ? !guardian.can_see_tag?(@tag) : raise_not_found
    @tag
  end

  def redirect_to_correct_tag(tag, filter: nil)
    # handle synonyms - redirect to parent
    tag = tag.target_tag if tag.target_tag_id.present?

    url = tag.url
    url += tag_edit_path_suffix
    url += "/l/#{filter}" if filter.present?

    if @filter_on_category
      slug_path = @filter_on_category.slug_path
      category_path = (slug_path + [@filter_on_category.id.to_s]).join("/")
      subcategory_mode = params[:no_subcategories] == true ? "none" : nil
      if subcategory_mode
        url =
          "#{Discourse.base_path}/tags/c/#{category_path}/#{subcategory_mode}/#{tag.slug_for_url}/#{tag.id}"
      else
        url = "#{Discourse.base_path}/tags/c/#{category_path}/#{tag.slug_for_url}/#{tag.id}"
      end
      url += "/l/#{filter}" if filter.present?
    end

    url += ".json" if request.format.json?
    if request.format.md?
      url += ".md"
      query =
        request.query_parameters.slice(*MarkdownEndpoint::ControllerSupport::SAFE_QUERY_PARAMETERS)
      url += "?#{query.to_query}" if query.present?
    elsif request.query_string.present?
      url += "?#{request.query_string}"
    end
    redirect_to url, status: :moved_permanently
  end

  def should_redirect_tag?(tag)
    return false if request.format.json?
    # intersection routes use tag_name, not tag_slug/tag_id - don't redirect
    return false if params[:additional_tag_names].present?
    # numeric-name fallback should only suppress redirects on legacy routes without a slug
    return false if @tag_found_by_name && params[:tag_slug].blank?

    if params[:tag_id].present?
      # new format - redirect if slug doesn't match
      params[:tag_slug] != tag.slug_for_url
    else
      # legacy format - always redirect browser requests
      true
    end
  end

  def ensure_tags_enabled
    raise Discourse::NotFound unless SiteSetting.tagging_enabled?
  end

  def tag_edit_path_suffix
    return "/edit/#{params[:tab]}" if params[:tab].present?
    return "/edit" if request.path.delete_prefix(Discourse.base_path).end_with?("/edit")

    ""
  end

  def self.tag_counts_json(tags, guardian)
    show_pm_tags = guardian.can_tag_pms?
    target_tag_ids = tags.filter_map(&:target_tag_id).uniq
    target_tags =
      if target_tag_ids.present?
        Tag.visible(guardian).where(id: target_tag_ids).select(:id, :name, :slug)
      else
        []
      end

    tags.map do |t|
      topic_count = t.public_send(Tag.topic_count_column(guardian))

      tag_name = t.name
      tag_description = t.description

      if ContentLocalization.show_translated_tag?(t, guardian)
        localization = t.get_localization
        tag_name = localization&.name || tag_name
        tag_description = localization&.description || tag_description
      end

      attrs = {
        id: t.id,
        text: tag_name,
        name: tag_name,
        slug: t.slug.presence || "#{t.id}-tag",
        description: tag_description,
        count: topic_count,
        pm_only: topic_count == 0 && t.pm_topic_count > 0,
        target_tag:
          if t.target_tag_id
            target = target_tags.find { |x| x.id == t.target_tag_id }
            target ? { id: target.id, name: target.name, slug: target.slug } : nil
          end,
      }

      attrs[:original_name] = t.name if tag_name != t.name

      if show_pm_tags && SiteSetting.display_personal_messages_tag_counts
        attrs[:pm_count] = t.pm_topic_count
      end

      attrs
    end
  end

  def set_category
    if request.path_parameters.include?(:category_slug_path_with_id)
      @filter_on_category = Category.find_by_slug_path_with_id(params[:category_slug_path_with_id])
    else
      slug_or_id = params[:category]
      return true if slug_or_id.nil?

      @filter_on_category = Category.query_category(slug_or_id, nil)
    end

    if !@filter_on_category
      permalink = Permalink.find_by_url("c/#{params[:category_slug_path_with_id]}")
      if permalink.present? && permalink.category_id &&
           guardian.can_see_permalink_target?(permalink)
        return(
          redirect_to "#{Discourse.base_path}/tags#{permalink.target_url}/#{params[:tag_name]}",
                      status: :moved_permanently
        )
      end
    end

    if !(@filter_on_category && guardian.can_see?(@filter_on_category))
      # 404 on 'access denied' to avoid leaking existence of category
      raise Discourse::NotFound
    end
  end

  def page_params
    route_params = { format: "json" }

    # include tag params
    if params[:tag_id].present?
      route_params[:tag_slug] = params[:tag_slug]
      route_params[:tag_id] = params[:tag_id]
    elsif params[:tag_name].present?
      route_params[:tag_name] = params[:tag_name]
    end

    if @filter_on_category
      if request.path_parameters.include?(:category_slug_path_with_id)
        slug_path = @filter_on_category.slug_path

        route_params[:category_slug_path_with_id] = (
          slug_path + [@filter_on_category.id.to_s]
        ).join("/")
      else
        route_params[:category] = @filter_on_category.slug_for_url
      end
    end

    route_params
  end

  def next_page_params
    page_params.merge(page: params[:page].to_i + 1)
  end

  def prev_page_params
    pg = params[:page].to_i
    if pg > 1
      page_params.merge(page: pg - 1)
    else
      page_params.merge(page: nil)
    end
  end

  def url_method(opts = {})
    if opts[:category_slug_path_with_id]
      if opts[:tag_id]
        "tag_category_#{action_name}_path"
      else
        "tag_category_#{action_name}_by_name_path"
      end
    else
      if opts[:tag_slug] && opts[:tag_id]
        # user-facing canonical URLs use slug/id format
        "tag_#{action_name}_with_slug_path"
      elsif opts[:tag_id]
        "tag_#{action_name}_path"
      else
        "tag_#{action_name}_by_name_path"
      end
    end
  end

  def construct_url_with(action, opts)
    page_params =
      case action
      when :prev
        prev_page_params
      when :next
        next_page_params
      else
        raise "unreachable"
      end

    opts = opts.merge(page_params)
    opts.delete(:category) if opts.include?(:category_slug_path_with_id)

    method = url_method(opts)

    begin
      url = public_send(method, opts)
    rescue ActionController::UrlGenerationError
      raise Discourse::NotFound
    end

    url.sub(".json?", "?")
  end

  def build_topic_list_options
    options =
      super.merge(
        page: params[:page],
        topic_ids: param_to_integer_list(:topic_ids),
        category: @filter_on_category ? @filter_on_category.id : params[:category],
        order: params[:order],
        ascending: params[:ascending],
        min_posts: params[:min_posts],
        max_posts: params[:max_posts],
        status: params[:status],
        filter: params[:filter],
        state: params[:state],
        search: params[:search],
        q: params[:q],
      )
    options[:no_subcategories] = true if params[:no_subcategories] == true ||
      params[:no_subcategories] == "true"
    options[:per_page] = params[:per_page].to_i.clamp(1, 30) if params[:per_page].present?

    tag_name_param = @tag_name || params[:tag_name]
    if tag_name_param == "none"
      options.delete(:tags)
      options[:no_tags] = true
    else
      options[:tags] = tag_params
      options[:match_all_tags] ||= true
    end

    options
  end

  def tag_params
    # params[:tags] is from query string for intersection filtering
    # @additional_tags is from URL path for /tags/intersection routes
    # if neither is set, use the primary tag name from URL
    if params[:tags].present?
      Array(params[:tags]).map(&:to_s).concat(Array(@additional_tags))
    elsif @additional_tags.present?
      [@tag_name].concat(Array(@additional_tags)).compact
    else
      [@tag_name].compact
    end
  end
end
