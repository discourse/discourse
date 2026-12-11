# frozen_string_literal: true

module DiscourseAi
  module InferredConcepts
    # Development-only sample data for inferred concepts work: a fictional
    # smart-home community with a concept hierarchy, related concepts that
    # co-occur on topics, per-day topic views, post sentiment and group
    # membership. Everything is deterministic for a given seed and is
    # recorded in PluginStore so it can be removed again.
    class SampleData
      STORE_KEY = "inferred_concepts_sample_data"

      CATEGORIES = [
        { name: "Support", color: "0E76BD" },
        { name: "Feature requests", color: "F1592A" },
        { name: "Show and tell", color: "3AB54A" },
        { name: "Integrations", color: "9EB83B" },
      ].freeze

      GROUPS = [
        { name: "beta_testers", full_name: "Beta testers" },
        { name: "pro_installers", full_name: "Pro installers" },
        { name: "subscribers", full_name: "Plus subscribers" },
      ].freeze

      FIRST_NAMES = %w[
        Ada
        Bea
        Cal
        Dev
        Eli
        Fay
        Gus
        Hana
        Ivo
        Jun
        Kai
        Lena
        Milo
        Nia
        Oto
        Pia
        Quin
        Rae
        Sol
        Tess
        Uma
        Vik
        Wren
        Xan
        Yara
        Zed
        Ari
        Bo
        Cyd
        Dov
        Emi
        Fen
        Gia
        Hal
        Ines
        Jax
      ].freeze
      LAST_NAMES = %w[Moss Hart Lin Okafor Reyes Novak Brandt Sato Park Quist Ferro Lund].freeze

      # bias: -1 (negative) .. 1 (positive). weight: relative topic volume.
      # trend: :steady, :rising, :falling or :spike (recent burst, more negative).
      TAXONOMY = [
        {
          name: "Getting started",
          description: "Unboxing, installing and first-time setup of the hub.",
          children: [
            {
              name: "Hub setup",
              aliases: %w[installation onboarding],
              bias: 0.2,
              weight: 3,
              category: "Support",
              group: "pro_installers",
              titles: [
                "Hub stuck on the pairing screen during setup",
                "Best place to mount the hub?",
                "Setup went smoothly in ten minutes",
              ],
            },
            {
              name: "Wi-Fi connectivity",
              aliases: ["wifi", "network drops"],
              bias: -0.5,
              weight: 4,
              category: "Support",
              group: "pro_installers",
              titles: [
                "Hub keeps dropping off 5 GHz Wi-Fi",
                "Mesh network and the hub do not get along",
                "Weak signal in the garage, any range tips?",
              ],
            },
            {
              name: "Firmware updates",
              aliases: ["firmware", "OTA updates"],
              bias: -0.1,
              weight: 2,
              trend: :spike,
              category: "Support",
              group: "beta_testers",
              titles: [
                "Firmware 4.2 bricked my hub",
                "Devices unresponsive after the latest update",
                "Can we schedule firmware updates for overnight?",
              ],
            },
          ],
        },
        {
          name: "Automations",
          description: "Rules that make devices react to time, presence or events.",
          children: [
            {
              name: "Schedules",
              bias: 0.1,
              weight: 3,
              category: "Feature requests",
              titles: [
                "Sunrise-based schedules drift by an hour",
                "Request: holiday mode for schedules",
                "My weekday and weekend schedule setup",
              ],
            },
            {
              name: "Scenes",
              aliases: ["routines"],
              bias: 0.6,
              weight: 3,
              trend: :rising,
              category: "Show and tell",
              titles: [
                "My movie night scene with dimming lights",
                "Share your favourite morning scene",
                "Scenes that trigger other scenes",
              ],
            },
            {
              name: "Geofencing",
              aliases: ["presence detection", "location"],
              bias: -0.2,
              weight: 2,
              category: "Feature requests",
              titles: [
                "Geofence fires when I am still at home",
                "Make geofencing work for the whole household",
                "Arriving home automation is finally reliable",
              ],
            },
          ],
        },
        {
          name: "Integrations",
          description: "Connecting the hub to third-party devices, assistants and services.",
          children: [
            {
              name: "Voice assistants",
              aliases: ["alexa", "google assistant", "siri"],
              bias: 0.4,
              weight: 3,
              category: "Integrations",
              titles: [
                "Voice commands for scenes work great",
                "Assistant says the device is not responding",
                "Which voice assistant works best with the hub?",
              ],
            },
            {
              name: "Zigbee devices",
              aliases: ["zigbee"],
              bias: 0.0,
              weight: 3,
              category: "Integrations",
              group: "pro_installers",
              titles: [
                "Third-party Zigbee sensor will not pair",
                "Zigbee range extenders that actually help",
                "List of Zigbee bulbs confirmed working",
              ],
            },
            {
              name: "Webhooks and API",
              aliases: ["api", "webhooks", "rest api"],
              bias: 0.3,
              weight: 2,
              trend: :rising,
              category: "Integrations",
              group: "beta_testers",
              titles: [
                "Webhook payload is missing the device name",
                "Built a dashboard with the local API",
                "API rate limits are too strict for polling",
              ],
            },
          ],
        },
        {
          name: "Energy monitoring",
          description: "Tracking consumption, production and cost of energy at home.",
          children: [
            {
              name: "Solar tracking",
              aliases: %w[solar pv],
              bias: 0.6,
              weight: 2,
              trend: :rising,
              category: "Show and tell",
              titles: [
                "Solar production graph is a game changer",
                "Run the dishwasher only on surplus solar",
                "Inverter integration shows zero at night",
              ],
            },
            {
              name: "Usage reports",
              aliases: ["energy reports"],
              bias: 0.1,
              weight: 2,
              category: "Feature requests",
              titles: [
                "Monthly energy report email request",
                "Usage report totals do not match my utility bill",
                "Export usage data to CSV",
              ],
            },
          ],
        },
        {
          name: "Home security",
          description: "Cameras, locks and alarms connected to the hub.",
          children: [
            {
              name: "Cameras",
              aliases: %w[video cctv],
              bias: -0.3,
              weight: 3,
              category: "Support",
              group: "subscribers",
              titles: [
                "Camera clips arrive minutes late",
                "Person detection is impressively accurate",
                "Night vision is blurry on the outdoor camera",
              ],
            },
            {
              name: "Door locks",
              aliases: ["smart locks"],
              bias: 0.0,
              weight: 2,
              trend: :falling,
              category: "Support",
              titles: [
                "Lock reports unlocked when it is locked",
                "Auto-lock after closing the door",
                "Guest codes for the smart lock",
              ],
            },
          ],
        },
        {
          name: "Billing",
          description: "Plans, payments, invoices and refunds.",
          children: [
            {
              name: "Subscription plans",
              aliases: ["plus plan", "pricing"],
              bias: -0.6,
              weight: 2,
              trend: :rising,
              category: "Support",
              group: "subscribers",
              titles: [
                "Why is cloud video recording now behind Plus?",
                "Annual plan price went up without notice",
                "Is the Plus plan worth it for a small flat?",
              ],
            },
            {
              name: "Refunds",
              bias: -0.7,
              weight: 1,
              category: "Support",
              group: "subscribers",
              titles: [
                "Still waiting for my refund after three weeks",
                "Charged twice for the same month",
                "Refund processed quickly, thanks support",
              ],
            },
          ],
        },
        {
          name: "Mobile app",
          description: "The iOS and Android companion apps.",
          children: [
            {
              name: "Notifications",
              aliases: ["push notifications", "alerts"],
              bias: -0.4,
              weight: 3,
              category: "Support",
              titles: [
                "Too many notifications from motion sensors",
                "Push notifications stopped on Android",
                "Critical alerts should bypass do not disturb",
              ],
            },
            {
              name: "Home screen widgets",
              aliases: ["widgets"],
              bias: 0.5,
              weight: 2,
              trend: :rising,
              category: "Show and tell",
              titles: [
                "New home screen widgets are excellent",
                "Widget does not refresh on iOS",
                "My widget layout for the whole house",
              ],
            },
          ],
        },
      ].freeze

      # Cross-branch pairs that tend to appear on the same topics
      # ("Co-occurring concepts" on the admin concept page).
      RELATED = [
        ["Wi-Fi connectivity", "Cameras"],
        ["Wi-Fi connectivity", "Zigbee devices"],
        ["Firmware updates", "Door locks"],
        ["Firmware updates", "Zigbee devices"],
        %w[Geofencing Notifications],
        ["Scenes", "Voice assistants"],
        ["Schedules", "Solar tracking"],
        ["Solar tracking", "Webhooks and API"],
        ["Subscription plans", "Cameras"],
        ["Refunds", "Subscription plans"],
        ["Home screen widgets", "Scenes"],
        ["Usage reports", "Webhooks and API"],
      ].freeze

      # Cross-branch pairs that are semantically close. Synthetic embeddings put
      # them (and siblings) near each other ("Neighbor concepts").
      NEIGHBORS = [
        ["Wi-Fi connectivity", "Zigbee devices"],
        ["Firmware updates", "Door locks"],
        %w[Cameras Notifications],
        ["Usage reports", "Subscription plans"],
        ["Scenes", "Voice assistants"],
        ["Home screen widgets", "Scenes"],
        ["Webhooks and API", "Schedules"],
        ["Geofencing", "Door locks"],
      ].freeze

      SENTIMENT_LINES = {
        positive: [
          "This works really well now, thank you!",
          "Great job, this made my setup so much better.",
          "Happy to report it has been rock solid for a week.",
          "Love this. Exactly what I was hoping for.",
          "Thanks, that tip fixed it for me too.",
        ],
        neutral: [
          "Which model and app version are you on?",
          "Here is how my setup is configured, for comparison.",
          "I have the same setup and will test this tonight.",
          "There is a setting for this under Advanced, if that helps.",
          "Following this topic.",
        ],
        negative: [
          "Same problem here and it is really frustrating.",
          "This has been broken for weeks and nobody responds.",
          "Honestly disappointed, I am considering returning the hub.",
          "Still happening after the workaround. Not acceptable.",
          "This keeps getting worse with every update.",
        ],
      }.freeze

      attr_reader :log

      # Same opt-in as `rake dev:populate`: production sites (such as PR
      # sandboxes) need ALLOW_DEV_POPULATE=1.
      def self.ensure_allowed!
        if Rails.env.production? && ENV["ALLOW_DEV_POPULATE"] != "1"
          raise 'To run this on a production site, set the `ALLOW_DEV_POPULATE` environment variable to "1"'
        end
      end

      def self.populated?
        PluginStore.get(DiscourseAi::PLUGIN_NAME, STORE_KEY).present?
      end

      def initialize(topics: 240, days: 120, seed: 42, log: nil)
        @topic_count = topics.to_i
        @days = days.to_i
        @random = Random.new(seed.to_i)
        @log = log || ->(msg) { puts msg }
        @now = Time.zone.now
        @record = { user_ids: [], group_ids: [], category_ids: [], concept_ids: [], topic_ids: [] }
      end

      def populate!
        self.class.ensure_allowed!
        if self.class.populated?
          raise "Sample data already present. Run ai:concepts:depopulate first."
        end

        RateLimiter.disable
        @sentiment_model =
          DiscourseAi::Sentiment::PostClassification.active_model_name_for(:sentiment)

        create_categories
        create_users_and_groups
        create_concepts
        create_topics
        create_concept_embeddings

        PluginStore.set(DiscourseAi::PLUGIN_NAME, STORE_KEY, @record)
        summary
      ensure
        RateLimiter.enable
      end

      def self.depopulate!(log: ->(msg) { puts msg })
        ensure_allowed!

        record = PluginStore.get(DiscourseAi::PLUGIN_NAME, STORE_KEY)
        return log.call("No inferred concepts sample data found.") if record.blank?
        record = record.with_indifferent_access

        topic_ids = record[:topic_ids]
        post_ids = Post.with_deleted.where(topic_id: topic_ids).pluck(:id)

        ClassificationResult.where(target_type: "Post", target_id: post_ids).delete_all
        InferredConceptPost.where(post_id: post_ids).delete_all
        InferredConceptTopic.where(topic_id: topic_ids).delete_all
        TopicViewStat.where(topic_id: topic_ids).delete_all
        TopicViewItem.where(topic_id: topic_ids).delete_all
        PostTiming.where(topic_id: topic_ids).delete_all
        PostAction.where(post_id: post_ids).delete_all

        system_user = Discourse.system_user
        Topic
          .with_deleted
          .where(id: topic_ids)
          .find_each do |topic|
            first_post = topic.posts.with_deleted.find_by(post_number: 1)
            if first_post
              PostDestroyer.new(
                system_user,
                first_post,
                force_destroy: true,
                context: "ai:concepts:depopulate",
              ).destroy
            else
              topic.destroy!
            end
          end

        InferredConcept.where(id: record[:concept_ids]).order(parent_id: :desc).destroy_all
        Group.where(id: record[:group_ids]).destroy_all
        User
          .where(id: record[:user_ids])
          .find_each do |user|
            # Their topics are gone, but the stats still say "has old posts",
            # which would stop staff from deleting the backdated users.
            user.user_stat&.update_columns(first_post_created_at: nil, post_count: 0)
            UserDestroyer.new(system_user).destroy(
              user,
              delete_posts: true,
              context: "ai:concepts:depopulate",
            )
          end
        Category
          .where(id: record[:category_ids])
          .find_each do |category|
            if category.topics.where.not(id: category.topic_id).exists?
              log.call("Keeping category #{category.name}: it has other topics")
            else
              category.destroy!
            end
          end

        PluginStore.remove(DiscourseAi::PLUGIN_NAME, STORE_KEY)
        log.call(
          "Removed #{topic_ids.size} topics, #{record[:concept_ids].size} concepts, #{record[:user_ids].size} users.",
        )
      end

      private

      def create_categories
        @categories =
          CATEGORIES.to_h do |attrs|
            category = Category.find_by(name: attrs[:name])
            if !category
              category =
                Category.create!(
                  name: attrs[:name],
                  color: attrs[:color],
                  user: Discourse.system_user,
                )
              @record[:category_ids] << category.id
            end
            [attrs[:name], category]
          end
      end

      def create_users_and_groups
        @users =
          FIRST_NAMES.each_with_index.map do |first, index|
            last = LAST_NAMES[index % LAST_NAMES.size]
            username = "#{first}_#{last}".downcase
            user = User.find_by(username: username)
            if !user
              user =
                User.create!(
                  username: username,
                  name: "#{first} #{last}",
                  email: "#{username}@concepts.invalid",
                  active: true,
                  approved: true,
                  trust_level: [1, 1, 2, 2, 3].sample(random: @random),
                )
              @record[:user_ids] << user.id
            end
            user
          end

        @group_members = {}
        GROUPS.each_with_index do |attrs, index|
          group = Group.find_by(name: attrs[:name])
          if !group
            group =
              Group.create!(
                name: attrs[:name],
                full_name: attrs[:full_name],
                visibility_level: Group.visibility_levels[:public],
              )
            @record[:group_ids] << group.id
          end
          # Overlapping slices so some people are in more than one group.
          members = @users.each_slice(12).to_a[index] + @users.sample(4, random: @random)
          members.uniq.each { |user| group.add(user) }
          @group_members[attrs[:name]] = members.uniq
        end
      end

      def create_concepts
        @leaves = []
        @concepts = {}

        TAXONOMY.each do |root|
          parent = find_or_create_concept(name: root[:name], description: root[:description])
          root[:children].each do |leaf|
            concept =
              find_or_create_concept(
                name: leaf[:name],
                description: "#{leaf[:name]} in the context of #{root[:name].downcase}.",
                aliases: leaf[:aliases] || [],
                parent: parent,
              )
            @leaves << leaf.merge(concept: concept, parent: parent)
          end
        end

        @related = Hash.new { |hash, key| hash[key] = [] }
        RELATED.each do |a, b|
          @related[a] << b
          @related[b] << a
        end
      end

      def find_or_create_concept(name:, description:, aliases: [], parent: nil)
        concept = InferredConcept.find_by(name: name)
        if !concept
          concept =
            InferredConcept.create!(
              name: name,
              description: description,
              aliases: aliases,
              parent: parent,
              status: :active,
            )
          @record[:concept_ids] << concept.id
        end
        @concepts[name] = concept
      end

      def create_topics
        @topic_count.times do |index|
          created_at = random_created_at
          leaf = pick_leaf(created_at)
          create_topic(leaf, created_at, index)
          log.call("  #{index + 1}/#{@topic_count} topics") if ((index + 1) % 50).zero?
        end
      end

      def random_created_at
        # Skew towards recent days so the default 28 day window is busy.
        days_ago = (@days * (@random.rand**1.6)).floor
        (@now - days_ago.days - @random.rand(0..23).hours - @random.rand(0..59).minutes)
      end

      def recency(time)
        1.0 - ((@now - time) / @days.days).clamp(0.0, 1.0)
      end

      def spiking?(leaf, time)
        leaf[:trend] == :spike && (@now - time) < 10.days
      end

      def pick_leaf(created_at)
        r = recency(created_at)
        weights =
          @leaves.map do |leaf|
            base = leaf[:weight].to_f
            case leaf[:trend]
            when :rising
              base * (0.3 + 1.7 * r)
            when :falling
              base * (1.7 - 1.4 * r)
            when :spike
              spiking?(leaf, created_at) ? base * 6 : base * 0.6
            else
              base
            end
          end
        pick_weighted(@leaves, weights)
      end

      def pick_weighted(items, weights)
        target = @random.rand * weights.sum
        items.each_with_index do |item, index|
          target -= weights[index]
          return item if target <= 0
        end
        items.last
      end

      def topic_concepts(leaf)
        links = [[leaf[:concept], @random.rand(0.75..0.98).round(2), true]]
        links << [leaf[:parent], @random.rand(0.4..0.7).round(2), false] if @random.rand < 0.5
        @related[leaf[:name]].each do |name|
          links << [@concepts[name], @random.rand(0.35..0.75).round(2), false] if @random.rand < 0.3
        end
        if @random.rand < 0.08
          other = @leaves.sample(random: @random)[:concept]
          links << [other, @random.rand(0.2..0.4).round(2), false]
        end
        links.uniq { |concept, _, _| concept.id }
      end

      def pick_author(leaf)
        group = leaf[:group]
        if group && @random.rand < 0.6
          @group_members[group].sample(random: @random)
        else
          @users.sample(random: @random)
        end
      end

      def sentiment_for(leaf, time)
        bias = leaf[:bias]
        bias = -0.8 if spiking?(leaf, time)
        score = bias + gaussian * 0.55
        if score > 0.35
          :positive
        elsif score < -0.35
          :negative
        else
          :neutral
        end
      end

      def gaussian
        # Box-Muller
        Math.sqrt(-2 * Math.log(1 - @random.rand)) * Math.cos(2 * Math::PI * @random.rand)
      end

      def classification(label)
        dominant = @random.rand(0.62..0.95)
        rest = 1.0 - dominant
        split = @random.rand * rest
        others = %i[positive neutral negative] - [label]
        { label => dominant, others[0] => split, others[1] => rest - split }.transform_values do |v|
          v.round(4)
        end
      end

      def create_topic(leaf, created_at, index)
        concepts = topic_concepts(leaf)
        category =
          if @random.rand < 0.8
            @categories[leaf[:category]]
          else
            @categories.values.sample(random: @random)
          end
        title = leaf[:titles].sample(random: @random)
        first_sentiment = sentiment_for(leaf, created_at)
        raw = <<~MD
          #{SENTIMENT_LINES[first_sentiment].sample(random: @random)}

          This is about **#{leaf[:name].downcase}** (#{leaf[:parent].name.downcase}). #{title}.
          #{concepts.drop(1).map { |c, _, _| "It also touches on #{c.name.downcase}." }.join(" ")}
        MD

        post =
          PostCreator.new(
            pick_author(leaf),
            title: title,
            raw: raw,
            category: category.id,
            created_at: created_at,
            skip_validations: true,
            skip_jobs: true,
          ).create!
        topic = post.topic
        @record[:topic_ids] << topic.id

        concepts.each do |concept, relevance, primary|
          InferredConceptTopic.create!(
            topic: topic,
            inferred_concept: concept,
            relevance: relevance,
            primary: primary,
          )
          InferredConceptPost.create!(
            post: post,
            inferred_concept: concept,
            relevance: relevance,
            primary: primary,
          )
        end
        classify(post, first_sentiment)

        reply_count = (leaf[:weight] * @random.rand * 3).round
        reply_count += 8 if spiking?(leaf, created_at)
        last_time = created_at
        reply_count.times do |n|
          last_time = [last_time + @random.rand(10..600).minutes, @now].min
          sentiment = sentiment_for(leaf, last_time)
          reply_concept = @random.rand < 0.15 ? concepts.sample(random: @random)[0] : leaf[:concept]
          reply =
            PostCreator.new(
              @users.sample(random: @random),
              topic_id: topic.id,
              raw:
                "#{SENTIMENT_LINES[sentiment].sample(random: @random)} (#{reply_concept.name.downcase}, reply #{n + 1})",
              created_at: last_time,
              skip_validations: true,
              skip_jobs: true,
            ).create!
          if @random.rand < 0.75
            InferredConceptPost.create!(
              post: reply,
              inferred_concept: reply_concept,
              relevance: @random.rand(0.5..0.9).round(2),
              primary: reply_concept == leaf[:concept],
            )
          end
          classify(reply, sentiment)
        end

        create_views(topic, leaf, created_at, reply_count)
      end

      def classify(post, label)
        ClassificationResult.create!(
          target: post,
          model_used: @sentiment_model,
          classification_type: "sentiment",
          classification: classification(label),
        )
      end

      def create_views(topic, leaf, created_at, reply_count)
        total = (leaf[:weight] * (reply_count + 2) * 12 * Math.exp(gaussian * 0.6)).round
        start_day = created_at.to_date
        days = (start_day..@now.to_date).to_a
        shares = days.each_with_index.map { |_, i| Math.exp(-i / 6.0) + 0.03 }
        share_sum = shares.sum

        rows =
          days.each_with_index.filter_map do |day, i|
            views = (total * shares[i] / share_sum).round
            next if views.zero?
            anonymous = (views * @random.rand(0.3..0.7)).round
            {
              topic_id: topic.id,
              viewed_at: day,
              anonymous_views: anonymous,
              logged_in_views: views - anonymous,
            }
          end

        TopicViewStat.insert_all(rows) if rows.present?
        create_viewers(topic, leaf, rows)
        topic.update_columns(
          views: rows.sum { |row| row[:anonymous_views] + row[:logged_in_views] },
        )
      end

      # topic_views keeps one row per logged-in user and topic (the first view),
      # which is what lets views be broken down by group. post_timings records
      # which posts each of those users read, and some of them like posts.
      def create_viewers(topic, leaf, view_rows)
        logged_in = view_rows.sum { |row| row[:logged_in_views] }
        count = [(logged_in / 3.0).ceil, @users.size - 6].min
        return if count <= 0

        group_members = leaf[:group] ? @group_members[leaf[:group]] : []
        weights = @users.map { |user| group_members.include?(user) ? 4.0 : 1.0 }
        viewers = []
        pool = @users.dup
        while viewers.size < count && pool.any?
          picked = pick_weighted(pool, pool.map { |u| weights[@users.index(u)] })
          viewers << pool.delete(picked)
        end

        days = view_rows.map { |row| row[:viewed_at] }
        day_weights = view_rows.map { |row| row[:logged_in_views].to_f + 0.1 }
        max_post = topic.posts.maximum(:post_number) || 1

        TopicViewItem.insert_all(
          viewers.map do |user|
            { topic_id: topic.id, user_id: user.id, viewed_at: pick_weighted(days, day_weights) }
          end,
        )
        PostTiming.insert_all(
          viewers.flat_map do |user|
            (1..@random.rand(1..max_post)).map do |post_number|
              {
                topic_id: topic.id,
                post_number: post_number,
                user_id: user.id,
                msecs: @random.rand(2_000..30_000),
              }
            end
          end,
        )

        posts = topic.posts.pluck(:post_number, :id, :created_at).to_h { |n, id, at| [n, [id, at]] }
        likes =
          viewers.flat_map do |user|
            posts.filter_map do |_, (post_id, created_at)|
              next if @random.rand > 0.12
              liked_at = [created_at + @random.rand(5..2_000).minutes, @now].min
              {
                post_id: post_id,
                user_id: user.id,
                post_action_type_id: PostActionType::LIKE_POST_ACTION_ID,
                created_at: liked_at,
                updated_at: liked_at,
              }
            end
          end
        return if likes.empty?

        PostAction.insert_all(likes)
        likes
          .group_by { |like| like[:post_id] }
          .each { |post_id, rows| Post.where(id: post_id).update_all(like_count: rows.size) }
        topic.update_columns(like_count: likes.size)
      end

      # Synthetic vectors so "Neighbor concepts" works without calling an
      # embeddings provider. Only written when an embedding model is selected;
      # the real pipeline replaces them when concepts are re-embedded.
      def create_concept_embeddings
        return if !DiscourseAi::Embeddings.enabled?

        vector_def = EmbeddingDefinition.find(SiteSetting.ai_embeddings_selected_model)
        dims = vector_def.dimensions.to_i
        random_vector = -> { Array.new(dims) { gaussian } }
        schema = DiscourseAi::Embeddings::Schema.for(InferredConcept, vector_def: vector_def)

        bases = {}
        TAXONOMY.each { |root| bases[root[:name]] = random_vector.call }
        shared = NEIGHBORS.to_h { |pair| [pair, random_vector.call] }

        @concepts.each do |name, concept|
          leaf = @leaves.find { |l| l[:name] == name }
          vector =
            if leaf
              base = bases[leaf[:parent].name]
              own = random_vector.call
              mixed = base.each_with_index.map { |v, i| 0.55 * v + 0.6 * own[i] }
              NEIGHBORS.each do |pair|
                next if pair.exclude?(name)
                mixed = mixed.each_with_index.map { |v, i| v + 0.6 * shared[pair][i] }
              end
              mixed
            else
              bases[name]
            end
          norm = Math.sqrt(vector.sum { |v| v * v })
          schema.store(concept, vector.map { |v| (v / norm).round(5) }, "sample-data")
        end
        @embedded = vector_def.display_name
      end

      def summary
        topic_ids = @record[:topic_ids]
        post_ids = Post.where(topic_id: topic_ids).pluck(:id)
        log.call(<<~TEXT)
          Inferred concepts sample data created:
            concepts: #{@concepts.size} (#{@leaves.size} leaves under #{TAXONOMY.size} parents)
            topics: #{topic_ids.size}, posts: #{post_ids.size}
            users: #{@users.size}, groups: #{GROUPS.map { |g| g[:name] }.join(", ")}
            categories: #{@categories.keys.join(", ")}
            topic views over #{@days} days: #{TopicViewStat.where(topic_id: topic_ids).sum("anonymous_views + logged_in_views")}
            sentiment model: #{@sentiment_model}
            logged-in viewers (topic_views): #{TopicViewItem.where(topic_id: topic_ids).count}
            concept embeddings: #{@embedded ? "synthetic, for #{@embedded}" : "skipped (no embedding model selected)"}
        TEXT
        if !SiteSetting.inferred_concepts_enabled
          log.call(
            "Note: inferred_concepts_enabled is off, so concept: filters and UI stay hidden until embeddings are configured and it is enabled.",
          )
        end
      end
    end
  end
end
