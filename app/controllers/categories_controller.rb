# frozen_string_literal: true

class CategoriesController < ApplicationController
  include TopicQueryParams

  requires_login except: %i[
                   index
                   categories_and_latest
                   categories_and_top
                   categories_and_hot
                   show
                   redirect
                   find_by_slug
                   visible_groups
                   find
                   search
                 ]

  before_action :fetch_category, only: %i[show update destroy visible_groups convert_nested_replies]
  skip_before_action :check_xhr,
                     only: %i[
                       index
                       categories_and_latest
                       categories_and_top
                       categories_and_hot
                       redirect
                     ]
  skip_before_action :verify_authenticity_token, only: %i[search]

  # The front-end is POSTing data to this endpoint, but we're not modifying anything
  allow_in_readonly_mode :search

  SYMMETRICAL_CATEGORIES_TO_TOPICS_FACTOR = 1.5
  MIN_CATEGORIES_TOPICS = 5
  MAX_CATEGORIES_TOPICS = 100
  MAX_CATEGORIES_LIMIT = 25
  MAX_CATEGORY_SEARCH_TERM_LENGTH = 250
  MAX_CATEGORY_SEARCH_WORDS = 25
  MAX_CATEGORY_SEARCH_IDS = 5_000

  def redirect
    return if handle_permalink("/category/#{params[:path]}")
    redirect_to path(UrlHelper.encode("/c/#{params[:path]}"))
  end

  def index
    discourse_expires_in 1.minute

    @category_list = fetch_category_list

    respond_to do |format|
      format.html do
        @title =
          if current_homepage == "categories" && SiteSetting.short_site_description.present?
            "#{SiteSetting.title} - #{SiteSetting.short_site_description}"
          elsif current_homepage != "categories"
            "#{I18n.t("js.filters.categories.title")} - #{SiteSetting.title}"
          end

        @description = SiteSetting.site_description

        store_preloaded(
          @category_list.preload_key,
          MultiJson.dump(CategoryListSerializer.new(@category_list, scope: guardian)),
        )

        preload_topic_list

        render
      end

      format.json { render_serialized(@category_list, CategoryListSerializer) }
      format.md do
        render_markdown(
          MarkdownEndpoint::DirectoryRenderer.new.categories(
            @category_list,
            params.permit(:page, :parent_category_id, :include_subcategories, :tag).to_h,
          ),
        )
      end
    end
  end

  def categories_and_latest
    categories_and_topics(:latest)
  end

  def categories_and_top
    categories_and_topics(:top)
  end

  def categories_and_hot
    categories_and_topics(:hot)
  end

  def move
    guardian.ensure_can_create_category!

    params.require("category_id")
    params.require("position")

    if category = Category.find(params["category_id"])
      guardian.ensure_can_see!(category)
      category.move_to(params["position"].to_i)
      render json: success_json
    else
      render status: :internal_server_error, json: failed_json
    end
  end

  def reorder
    guardian.ensure_can_create_category!

    params.require(:mapping)
    change_requests = MultiJson.load(params[:mapping])
    by_category = Hash[change_requests.map { |cat, pos| [Category.find(cat.to_i), pos] }]

    unless guardian.is_admin?
      unless by_category.keys.all? { |c| guardian.can_see_category? c }
        raise Discourse::InvalidAccess
      end
    end

    by_category.each do |cat, pos|
      cat.position = pos
      cat.save! if cat.will_save_change_to_position?
    end

    render json: success_json
  end

  def types
    guardian.ensure_can_create_category!

    counts_by_type =
      Discourse
        .cache
        .fetch(Categories::TypeRegistry::COUNTS_CACHE_KEY, expires_in: 1.hour) do
          Categories::TypeRegistry.counts
        end

    # NOTE: Keep in mind types may not be visible if their visible? method relies
    # on an upcoming change, and that upcoming change's plugin is not configurable,
    # as is the case with some discourse hosted sites.
    types = Categories::TypeRegistry.list(only_visible: true, guardian:)
    render json: {
             types:,
             counts: counts_by_type,
             name_conflicts: Categories::TypeRegistry.name_conflicts(types, guardian:),
           }
  end

  def show
    guardian.ensure_can_see!(@category)

    if Category.topic_create_allowed(guardian).where(id: @category.id).exists?
      @category.permission = CategoryGroup.permission_types[:full]
    end

    render_serialized(
      @category,
      CategorySerializer,
      include_acl: true,
      include_restricted_child_access_groups: true,
    )
  end

  def evaluate_permissions
    Category::EvaluatePermissions.call(service_params) do
      on_success { render json: success_json.merge(current_user_will_lose_access: false) }
      on_failed_contract { |contract| render_json_error(contract.errors.full_messages) }
      on_failed_policy(:user_will_have_access) do
        render_json_error(
          I18n.t("category.errors.self_lockout"),
          extras: {
            current_user_will_lose_access: true,
          },
        )
      end
    end
  end

  MAX_DESCRIPTION_PARAM_LENGTH = CategoryCreator::MAX_DESCRIPTION_LENGTH

  def create
    guardian.ensure_can_create!(Category)
    position = category_params.delete(:position)
    category_type = params[:category_type]
    category_attributes = required_create_params

    configure_error = nil

    Category.transaction do
      @category = CategoryCreator.create(guardian, category_attributes)

      if @category.persisted?
        @category.move_to(position.to_i) if position

        if category_type.present?
          type_class = Categories::TypeRegistry.get(category_type.to_sym)
          allowed_setting_keys = type_class&.configuration_schema_keys(:category_settings) || []
          type_settings = params[:category_type_settings]&.slice(*allowed_setting_keys)&.permit!

          Categories::Configure.call(
            guardian:,
            params: {
              category_id: @category.id,
              category_type:,
              site_setting_configuration_values: params[:category_type_site_settings],
              category_configuration_values: [
                category_params[:custom_fields],
                type_settings,
              ].compact.reduce(:merge),
            },
          ) do
            on_failed_policy(:type_is_available) do
              configure_error = category_type_unavailable_error(category_type)
              raise ActiveRecord::Rollback
            end
          end
        end

        additional_category_types =
          Array(params[:category_types]).compact_blank.map(&:to_sym) -
            [category_type&.to_sym, :discussion].compact

        additional_category_types.each do |additional_category_type|
          Categories::Configure.call(
            guardian:,
            params: {
              category_id: @category.id,
              category_type: additional_category_type,
            },
          ) do
            on_failed_policy(:type_is_available) do
              configure_error = category_type_unavailable_error(additional_category_type)
              raise ActiveRecord::Rollback
            end
          end
        end

        @category.reload if category_type.present? || additional_category_types.any?
      end
    end

    if configure_error
      return render json: { errors: [configure_error] }, status: :unprocessable_entity
    end

    if @category.persisted?
      Category.set_permission!(guardian, @category)
      render_serialized(@category, CategorySerializer)
    else
      render_json_error(@category)
    end
  end

  def update
    return update_as_manager if !guardian.can_edit_category?(@category)

    guardian.ensure_can_edit!(@category)
    raise Discourse::InvalidParameters.new(:owner_user_ids) if params.key?(:owner_user_ids)

    attributes = category_params.to_h
    Categories::UpdateCategory.call(
      **service_params.deep_merge(params: update_service_params.merge(category_id: @category.id)),
      category: @category,
      attributes:,
      log_attributes: attributes.dup,
    ) do
      on_success do |category:|
        render json:
                 success_json.merge(
                   category:
                     CategorySerializer.new(
                       category,
                       scope: guardian,
                       include_acl: true,
                     ).serializable_hash,
                 )
      end
      on_failed_contract { |contract| render_json_error(contract.errors.full_messages) }
      on_failed_policy(:can_edit_category) { raise Discourse::InvalidAccess }
      on_failed_policy(:can_assign_moderation_acl) { raise Discourse::InvalidAccess }
      on_failed_step(:ensure_category_types_available) do |step|
        render json: {
                 errors: [category_type_unavailable_error(step.error)],
               },
               status: :unprocessable_entity
      end
      on_failed_step(:save_category) { |category:| render_json_error(category) }
      on_failed_step(:ensure_acl_assignable) do
        render_json_error(I18n.t("categories.moderation_acl.update_failed"))
      end
      on_failed_step(:apply_acl) do
        render_json_error(I18n.t("categories.moderation_acl.update_failed"))
      end
    end
  end

  def convert_nested_replies
    NestedTopic::ConvertCategory.call(
      service_params.deep_merge(params: { category_id: @category.id }),
    ) do
      on_success do |category:, converted_topic_count:|
        render json:
                 success_json.merge(
                   converted_topic_count: converted_topic_count,
                   nested_replies_conversion_completed:
                     category.nested_replies_conversion_completed?,
                 )
      end
      on_failed_contract { raise Discourse::InvalidParameters }
      on_model_not_found(:category) { raise Discourse::NotFound }
      on_failed_policy(:nested_replies_enabled) { raise Discourse::InvalidAccess }
      on_failed_policy(:can_edit_category) { raise Discourse::InvalidAccess }
      on_failed_policy(:category_nested_replies_enabled) { raise Discourse::InvalidAccess }
      on_failure { render json: failed_json, status: :unprocessable_entity }
    end
  end

  def create_restricted_child
    Category::CreateRestrictedChild.call(
      guardian:,
      params: {
        parent_category_id: params[:id],
        name: params[:name].to_s,
        description: params[:description].to_s,
        access_group_id: params[:access_group_id],
      },
    ) do
      on_success do |category:|
        category = Category.find(category.id)
        fresh_guardian = Guardian.new(current_user)
        Category.set_permission!(fresh_guardian, category)
        render_serialized(category, CategorySerializer, scope: fresh_guardian, status: :created)
      end
      on_failed_contract { raise Discourse::InvalidParameters }
      on_model_not_found(:parent_category) { raise Discourse::NotFound }
      on_failed_policy(:can_manage_parent) { raise Discourse::NotFound }
      on_failed_policy(:access_group_selectable) do
        raise Discourse::InvalidParameters.new(:access_group_id)
      end
      on_failed_step(:create_category) do |step|
        render_json_error(step.error, status: :unprocessable_entity)
      end
      on_failure { render json: failed_json, status: :unprocessable_entity }
    end
  end

  def update_slug
    @category = Category.find(params[:category_id].to_i)
    guardian.ensure_can_edit!(@category)

    custom_slug = params[:slug].to_s

    if custom_slug.blank?
      error = @category.errors.full_message(:slug, I18n.t("errors.messages.blank"))
      render_json_error(error)
    elsif @category.update(slug: custom_slug)
      render json: success_json
    else
      render_json_error(@category)
    end
  end

  def set_notifications
    category = Category.find(params[:category_id].to_i)
    guardian.ensure_can_see!(category)
    notification_level = params[:notification_level].to_i

    CategoryUser.set_notification_level_for_category(current_user, notification_level, category.id)
    render json:
             success_json.merge(
               {
                 indirectly_muted_category_ids:
                   CategoryUser.indirectly_muted_category_ids(current_user),
               },
             )
  end

  def destroy
    CategoryDestroyer.destroy(guardian, @category)

    render json: success_json
  end

  def find_by_slug
    params.require(:category_slug)
    @category =
      Category.includes(:category_setting).find_by_slug_path(params[:category_slug].split("/"))

    raise Discourse::NotFound if @category.blank?

    if !guardian.can_see?(@category)
      if SiteSetting.detailed_404 && group = @category.access_category_via_group
        raise Discourse::InvalidAccess.new(
                "not in group",
                @category,
                custom_message: "not_in_group.title_category",
                custom_message_params: {
                  group: group.name,
                },
                group: group,
              )
      else
        raise Discourse::NotFound
      end
    end

    @category.permission = CategoryGroup.permission_types[:full] if Category
      .topic_create_allowed(guardian)
      .where(id: @category.id)
      .exists?
    Category.preload_user_fields!(guardian, [@category])

    render_serialized(@category, CategorySerializer, include_acl: params[:include_acl].present?)
  end

  def visible_groups
    @guardian.ensure_can_see!(@category)

    groups =
      if !@category.groups.exists?(id: Group::AUTO_GROUPS[:everyone])
        @category.groups.merge(Group.visible_groups(current_user)).pluck("name")
      end

    render json: success_json.merge(groups: groups || [])
  end

  def find
    categories = []
    serializer = params[:include_permissions] ? CategorySerializer : SiteCategorySerializer

    if params[:ids].present?
      categories = Category.secured(guardian).where(id: params[:ids])
    elsif params[:slug_path].present?
      category = Category.find_by_slug_path(params[:slug_path].split("/"))
      raise Discourse::NotFound if category.blank?
      guardian.ensure_can_see!(category)

      ancestors = Category.secured(guardian).with_ancestors(category.id).where.not(id: category.id)
      categories = [*ancestors, category]
    elsif params[:slug_path_with_id].present?
      category = Category.find_by_slug_path_with_id(params[:slug_path_with_id])
      raise Discourse::NotFound if category.blank?
      guardian.ensure_can_see!(category)

      ancestors = Category.secured(guardian).with_ancestors(category.id).where.not(id: category.id)
      categories = [*ancestors, category]
    end

    raise Discourse::NotFound if categories.blank?

    Category.preload_user_fields!(guardian, categories)

    if serializer == SiteCategorySerializer && Site.preloaded_category_custom_fields.present?
      Category.preload_custom_fields(categories, Site.preloaded_category_custom_fields)
    end

    options = { root: :categories, scope: guardian }
    if serializer == CategorySerializer && params[:include_acl].present?
      options.merge!(include_acl: true, acl_category_id: categories.last.id)
    end

    render_serialized(categories, serializer, **options)
  end

  def hierarchical_search
    Category::HierarchicalSearch.call(service_params) do
      on_success do |categories:|
        render_json_dump(
          categories: serialize_data(categories, SiteCategorySerializer, scope: guardian),
        )
      end
      on_failed_contract do |contract|
        render json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request
      end
      on_failure { render json: failed_json, status: :unprocessable_entity }
    end
  end

  def search
    term = params[:term].to_s.strip[0, MAX_CATEGORY_SEARCH_TERM_LENGTH]
    parent_category_id = params[:parent_category_id].to_i if params[:parent_category_id].present?
    include_uncategorized =
      (
        if params[:include_uncategorized].present?
          ActiveModel::Type::Boolean.new.cast(params[:include_uncategorized])
        else
          true
        end
      )
    select_category_ids = category_search_ids(:select_category_ids)
    reject_category_ids = category_search_ids(:reject_category_ids)
    include_subcategories =
      if params[:include_subcategories].present?
        ActiveModel::Type::Boolean.new.cast(params[:include_subcategories])
      else
        true
      end
    include_ancestors =
      if params[:include_ancestors].present?
        ActiveModel::Type::Boolean.new.cast(params[:include_ancestors])
      else
        false
      end
    prioritized_category_id = params[:prioritized_category_id].to_i if params[
      :prioritized_category_id
    ].present?
    limit =
      (
        if params[:limit].present?
          params[:limit].to_i.clamp(1, MAX_CATEGORIES_LIMIT)
        else
          MAX_CATEGORIES_LIMIT
        end
      )
    page = [1, params[:page].to_i].max

    categories = Category.secured(guardian)

    if term.present?
      words = []
      term.scan(/\S+/) do |word|
        words << word
        break if words.size >= MAX_CATEGORY_SEARCH_WORDS
      end

      # Wildcards are escaped after normalization, which can turn a character into `%` or `_`.
      literal_pattern =
        "'%' || replace(replace(replace(#{Category.normalize_sql("?")}, '\\', '\\\\'), '%', '\\%'), '_', '\\_') || '%'"
      words.each do |word|
        categories =
          categories.where("#{Category.normalize_sql("name")} ILIKE #{literal_pattern}", word)
      end
    end

    categories =
      (
        if parent_category_id != -1
          categories.where(parent_category_id: parent_category_id)
        else
          categories.where(parent_category_id: nil)
        end
      ) if parent_category_id.present?

    categories =
      categories.where.not(id: SiteSetting.uncategorized_category_id) if !include_uncategorized

    categories = categories.where(id: select_category_ids) if select_category_ids

    categories = categories.where.not(id: reject_category_ids) if reject_category_ids

    categories = categories.where(parent_category_id: nil) if !include_subcategories

    categories_count = categories.count

    categories =
      categories
        .includes(
          :uploaded_logo,
          :uploaded_logo_dark,
          :uploaded_background,
          :uploaded_background_dark,
          :form_templates,
          category_required_tag_groups: :tag_group,
        )
        .joins("LEFT JOIN topics t on t.id = categories.topic_id")
        .select("categories.*, t.slug topic_slug")
        .order(
          "starts_with(#{Category.normalize_sql("categories.name")}, #{Category.normalize_sql(ActiveRecord::Base.connection.quote(term))}) DESC",
          "categories.parent_category_id IS NULL DESC",
          "categories.id IS NOT DISTINCT FROM #{ActiveRecord::Base.connection.quote(prioritized_category_id)} DESC",
          "categories.parent_category_id IS NOT DISTINCT FROM #{ActiveRecord::Base.connection.quote(prioritized_category_id)} DESC",
          "categories.id ASC",
        )
        .limit(limit)
        .offset((page - 1) * limit)

    if Site.preloaded_category_custom_fields.present?
      Category.preload_custom_fields(categories, Site.preloaded_category_custom_fields)
    end

    Category.preload_user_fields!(guardian, categories)

    response = {
      categories_count: categories_count,
      categories: serialize_data(categories, SiteCategorySerializer, scope: guardian),
    }

    if include_ancestors
      ancestors = Category.secured(guardian).ancestors_of(categories.map(&:id))
      Category.preload_user_fields!(guardian, ancestors)
      response[:ancestors] = serialize_data(ancestors, SiteCategorySerializer, scope: guardian)
    end

    render_json_dump(response)
  end

  private

  def category_search_ids(key)
    return if !params[key].is_a?(Array)

    ids = params[key].flatten
    raise Discourse::InvalidParameters.new(key) if ids.size > MAX_CATEGORY_SEARCH_IDS

    ids.map(&:presence)
  end

  def category_type_unavailable_error(category_type)
    type_id = category_type.to_sym
    type_class = Categories::TypeRegistry.get(type_id)

    if type_class&.enables_plugin?
      plugin_name = Categories::TypeRegistry.plugin_display_name(type_id)
      I18n.t("category_types.requires_plugin", type_name: category_type.to_s.humanize, plugin_name:)
    else
      I18n.t("category_types.not_available", type_name: category_type.to_s.humanize)
    end
  end

  def update_as_manager
    raise Discourse::InvalidAccess if !guardian.can_manage_category_settings?(@category)

    submitted_keys = managed_submitted_keys
    attributes = params.permit(*Categories::UpdateManagedCategory::ATTRIBUTES).to_h.symbolize_keys

    Categories::UpdateManagedCategory.call(
      guardian:,
      params: {
        category_id: @category.id,
      },
      attributes:,
      submitted_keys:,
      requested_permissions: managed_permissions_param,
    ) do
      on_success do |category:|
        category = Category.find(category.id)
        Category.set_permission!(guardian, category)
        render json:
                 success_json.merge(
                   category: CategorySerializer.new(category, scope: guardian).serializable_hash,
                 )
      end
      on_failed_contract { raise Discourse::InvalidParameters }
      on_model_not_found(:category) { raise Discourse::NotFound }
      on_failed_policy(:can_manage_category) { raise Discourse::InvalidAccess }
      on_failed_policy(:attributes_allowed) { raise Discourse::InvalidParameters }
      on_failed_step(:resolve_permissions) do |step|
        render_json_error(step.error, status: :unprocessable_entity)
      end
      on_failed_step(:update_category) do |step|
        render_json_error(step.error, status: :unprocessable_entity)
      end
      on_failed_policy(:visibility_unchanged) do
        render_json_error(I18n.t("category.errors.invalid_permissions"), status: 422)
      end
      on_failed_policy(:reach_preserved) do
        render_json_error(I18n.t("category.errors.invalid_permissions"), status: 422)
      end
      on_failure { render json: failed_json, status: :unprocessable_entity }
    end
  end

  # Body and query keys the client really sent. The JSON wrapper Rails adds
  # under the model name is only tolerated when it holds nothing extra.
  def managed_submitted_keys
    sent = request.request_parameters.merge(request.query_parameters).except("id", "format")
    wrapper = sent.delete("category")
    if wrapper && !(wrapper.is_a?(Hash) && wrapper.keys.all? { |key| sent.key?(key) })
      raise Discourse::InvalidParameters.new(:category)
    end

    sent.keys.map(&:to_sym)
  end

  def managed_permissions_param
    return {} if !params.key?(:permissions)

    permissions = params[:permissions]
    if !permissions.is_a?(ActionController::Parameters)
      raise Discourse::InvalidParameters.new(:permissions)
    end

    permissions.to_unsafe_h.transform_values do |value|
      Integer(value, exception: false) || raise(Discourse::InvalidParameters.new(:permissions))
    end
  end

  def update_service_params
    {
      acl_entries: acl_entries_param,
      category_types: (Array(params[:category_types]) if params.key?(:category_types)),
      category_type_settings: params[:category_type_settings]&.permit!&.to_h,
      category_type_site_settings: params[:category_type_site_settings]&.permit!&.to_h,
    }.compact
  end

  # nil (key omitted) leaves the ACL unchanged; an empty array clears the grants.
  def acl_entries_param
    return unless params.key?(:acl)

    entries = params[:acl]
    if !entries.is_a?(Array) || entries.any? { |entry| !entry.is_a?(ActionController::Parameters) }
      raise Discourse::InvalidParameters.new(:acl)
    end

    entries.map { |entry| entry.permit(:type, :id, :permission, :apply_to_children).to_h }
  end

  def topics_per_page
    return SiteSetting.categories_topics if SiteSetting.categories_topics > 0

    count = Category.secured(guardian).where(parent_category: nil).count
    count = (SYMMETRICAL_CATEGORIES_TO_TOPICS_FACTOR * count).to_i
    count.clamp(MIN_CATEGORIES_TOPICS, MAX_CATEGORIES_TOPICS)
  end

  def categories_and_topics(topics_filter)
    discourse_expires_in 1.minute

    result = CategoryAndTopicLists.new
    result.category_list = fetch_category_list
    result.topic_list = fetch_topic_list(topics_filter:)

    render_serialized(result, CategoryAndTopicListsSerializer, root: false)
  end

  def required_param_keys
    [:name]
  end

  def required_create_params
    required_param_keys.each { |key| params.require(key) }
    return category_params if category_params.key?(:permissions)

    types = [params[:category_type], *Array(params[:category_types])].compact_blank.uniq
    permissions = Categories::TypeRegistry.default_permissions(types)
    permissions ? category_params.to_h.merge(permissions:) : category_params
  end

  def category_params
    @category_params ||=
      begin
        if p = params[:permissions]
          p.each { |k, v| p[k] = v.to_i }
        end

        if SiteSetting.tagging_enabled
          params[:allowed_tags] = params[:allowed_tags].presence || [] if params[:allowed_tags]
          params[:allowed_tag_groups] = params[:allowed_tag_groups].presence || [] if params[
            :allowed_tag_groups
          ]
          params[:required_tag_groups] = params[:required_tag_groups].presence || [] if params[
            :required_tag_groups
          ]
        end

        conditional_param_keys = []
        if SiteSetting.enable_category_group_moderation?
          conditional_param_keys << { moderating_group_ids: [] }
        end

        if SiteSetting.content_localization_enabled?
          conditional_param_keys << :locale
          conditional_param_keys << { category_localizations: %i[id locale name description] }
        end

        permitted_params = [
          *required_param_keys,
          :position,
          :name,
          :color,
          :text_color,
          :style_type,
          :emoji,
          :icon,
          :email_in,
          :email_in_allow_strangers,
          :mailinglist_mirror,
          :all_topics_wiki,
          :allow_unlimited_owner_edits_on_first_post,
          :default_slow_mode_seconds,
          :parent_category_id,
          :auto_close_hours,
          :auto_close_based_on_last_post,
          :uploaded_logo_id,
          :uploaded_logo_dark_id,
          :uploaded_background_id,
          :uploaded_background_dark_id,
          :slug,
          :allow_badges,
          :topic_template,
          :topic_title_placeholder,
          :description,
          :description_mode,
          :simple_description,
          :sort_order,
          :sort_ascending,
          :topic_featured_link_allowed,
          :show_subcategory_list,
          :num_featured_topics,
          :default_view,
          :subcategory_list_style,
          :default_top_period,
          :minimum_required_tags,
          :navigate_to_first_post_after_read,
          :search_priority,
          :allow_global_tags,
          :read_only_banner,
          :default_list_filter,
          { topic_posting_review_group_ids: [] },
          { reply_posting_review_group_ids: [] },
          *conditional_param_keys,
        ]

        DiscoursePluginRegistry.category_update_param_with_callback.each do |param_name, config|
          permitted_params << param_name if config[:plugin].enabled?
        end

        result =
          params.permit(
            *permitted_params,
            category_setting_attributes: %i[
              auto_bump_cooldown_days
              num_auto_bump_daily
              require_reply_approval
              require_topic_approval
              nested_replies_default
              topic_posting_review_mode
              reply_posting_review_mode
            ],
            custom_fields: {
            },
            permissions: [*p.try(:keys)],
            allowed_tags: [],
            allowed_tag_groups: [],
            required_tag_groups: %i[name min_count],
            form_template_ids: [],
          )

        if result[:required_tag_groups] && !result[:required_tag_groups].is_a?(Array)
          raise Discourse::InvalidParameters.new(:required_tag_groups)
        end

        if @category
          DiscoursePluginRegistry.category_update_param_with_callback.each do |param_name, config|
            next if !config[:plugin].enabled?
            next if !result.key?(param_name)

            @category.instance_variable_set(:"@#{param_name}_callback_value", result[param_name])
            # remove from params so that AR doesn't try to set it as an attribute
            result.delete(param_name)
          end
        end

        result
      end
  end

  def fetch_category
    @category = Category.find_by_slug(params[:id]) || Category.find_by(id: params[:id].to_i)
    raise Discourse::NotFound if @category.blank?
  end

  def fetch_category_list
    parent_category =
      if params[:parent_category_id].present?
        Category.find_by_slug(params[:parent_category_id]) ||
          Category.find_by(id: params[:parent_category_id].to_i)
      elsif params[:category_slug_path_with_id].present?
        Category.find_by_slug_path_with_id(params[:category_slug_path_with_id])
      end

    include_topics =
      params[:include_topics] ||
        (parent_category && parent_category.subcategory_list_includes_topics?) ||
        SiteSetting.desktop_category_page_style == "categories_with_featured_topics" ||
        SiteSetting.desktop_category_page_style == "subcategories_with_featured_topics" ||
        SiteSetting.desktop_category_page_style == "categories_boxes_with_topics" ||
        SiteSetting.desktop_category_page_style == "categories_with_top_topics" ||
        SiteSetting.mobile_category_page_style == "categories_with_featured_topics" ||
        SiteSetting.mobile_category_page_style == "categories_boxes_with_topics" ||
        SiteSetting.mobile_category_page_style == "subcategories_with_featured_topics"

    include_subcategories =
      SiteSetting.desktop_category_page_style == "subcategories_with_featured_topics" ||
        SiteSetting.mobile_category_page_style == "subcategories_with_featured_topics" ||
        params[:include_subcategories] == "true"

    category_options = {
      is_homepage: current_homepage == "categories",
      parent_category_id: parent_category&.id,
      include_topics: include_topics,
      include_subcategories: include_subcategories,
      include_pagination: request.format.md?,
      tag: params[:tag],
      page: params[:page].try(:to_i) || 1,
    }

    @category_list = CategoryList.new(guardian, category_options)
  end

  # The crawler layout renders categories only and emits no preloaded data, so
  # building and serializing the list would be pure waste.
  def preload_topic_list
    return if use_crawler_layout?

    @topic_list = fetch_topic_list
    return if @topic_list.blank? || @topic_list.topics.blank?

    store_preloaded(
      @topic_list.preload_key,
      MultiJson.dump(TopicListSerializer.new(@topic_list, scope: guardian)),
    )
  end

  def fetch_topic_list(topics_filter: nil)
    style =
      if topics_filter
        "categories_and_#{topics_filter}_topics"
      else
        SiteSetting.desktop_category_page_style
      end

    topic_options = { per_page: topics_per_page, no_definitions: true }
    topic_options.merge!(build_topic_list_options)
    topic_options[:order] = "created" if SiteSetting.desktop_category_page_style ==
      "categories_and_latest_topics_created_date"

    case style
    when "categories_and_latest_topics", "categories_and_latest_topics_created_date"
      @topic_list = build_topic_query(topic_options).list_latest
      @topic_list.more_topics_url = url_for(latest_path(sort: topic_options[:order]))
    when "categories_and_top_topics"
      @topic_list =
        build_topic_query(topic_options).list_top_for(SiteSetting.top_page_default_timeframe.to_sym)
      @topic_list.more_topics_url = url_for(top_path)
    when "categories_and_hot_topics"
      @topic_list = build_topic_query(topic_options).list_hot
      @topic_list.more_topics_url = url_for(hot_path)
    end

    @topic_list
  end
end
