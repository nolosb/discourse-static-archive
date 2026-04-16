# frozen_string_literal: true

require "pg"

module Archive
  class Database
    attr_reader :conn

    def initialize(config)
      @conn = PG.connect(
        dbname: config[:name],
        host: config[:host] || "localhost",
        port: config[:port] || 5432,
        user: config[:user],
        password: config[:password],
      )
      @conn.type_map_for_results = PG::BasicTypeMapForResults.new(@conn)
    end

    def close
      @conn.close
    end

    def site_settings
      rows = @conn.exec(<<~SQL)
        SELECT name, value FROM site_settings
        WHERE name IN (
          'title', 'site_description', 'short_site_description',
          'logo', 'logo_small', 'favicon'
        )
      SQL

      settings = rows.each_with_object({}) { |r, h| h[r["name"]] = r["value"] }

      logo_url = resolve_upload_url(settings["logo"])
      favicon_url = resolve_upload_url(settings["favicon"])

      Models::SiteSettings.new(
        title: settings["title"],
        site_description: settings["site_description"] || settings["short_site_description"],
        logo_url: logo_url,
        favicon_url: favicon_url,
      )
    end

    def categories
      rows = @conn.exec(<<~SQL)
        SELECT c.id, c.name, c.slug, c.description, c.color, c.text_color,
               c.parent_category_id, c.topic_count, c.position, c.uploaded_logo_id
        FROM categories c
        WHERE c.read_restricted = false
        ORDER BY c.position, c.name
      SQL

      cats = rows.map { |r| row_to_category(r) }
      build_category_tree(cats)
    end

    def topics(category_id: nil, tag_name: nil, limit: 30, offset: 0)
      conditions = [
        "t.visible = true",
        "t.deleted_at IS NULL",
        "t.archetype = 'regular'",
        "t.category_id NOT IN (SELECT id FROM categories WHERE read_restricted = true)",
      ]
      params = []

      if category_id
        params << category_id
        conditions << "t.category_id = $#{params.length}"
      end

      if tag_name
        params << tag_name
        conditions << "EXISTS (SELECT 1 FROM topic_tags tt JOIN tags tg ON tg.id = tt.tag_id WHERE tt.topic_id = t.id AND tg.name = $#{params.length})"
      end

      # On category pages, both globally-pinned and category-pinned topics
      # sort to the top. On the global/tag list, only globally-pinned topics do.
      order = if category_id
        "t.pinned_globally DESC NULLS LAST, t.pinned_at DESC NULLS LAST, t.bumped_at DESC"
      else
        "t.pinned_globally DESC NULLS LAST, t.bumped_at DESC"
      end

      sql = <<~SQL
        SELECT t.id, t.title, t.slug, t.category_id, t.user_id, t.created_at,
               t.posts_count, t.views, t.like_count, t.bumped_at, t.closed, t.archived,
               t.pinned_at, t.pinned_globally, t.excerpt
        FROM topics t
        WHERE #{conditions.join(" AND ")}
        ORDER BY #{order}
        LIMIT #{limit} OFFSET #{offset}
      SQL

      rows = @conn.exec_params(sql, params)
      rows.map { |r| row_to_topic(r) }
    end

    def topic_count(category_id: nil, tag_name: nil)
      conditions = [
        "t.visible = true",
        "t.deleted_at IS NULL",
        "t.archetype = 'regular'",
        "t.category_id NOT IN (SELECT id FROM categories WHERE read_restricted = true)",
      ]
      params = []

      if category_id
        params << category_id
        conditions << "t.category_id = $#{params.length}"
      end

      if tag_name
        params << tag_name
        conditions << "EXISTS (SELECT 1 FROM topic_tags tt JOIN tags tg ON tg.id = tt.tag_id WHERE tt.topic_id = t.id AND tg.name = $#{params.length})"
      end

      sql = "SELECT COUNT(*) as count FROM topics t WHERE #{conditions.join(" AND ")}"
      @conn.exec_params(sql, params).first["count"]
    end

    def posts_for_topic(topic_id, limit: 20, offset: 0)
      rows = @conn.exec_params(<<~SQL, [topic_id, limit, offset])
        SELECT p.id, p.topic_id, p.post_number, p.user_id, p.created_at, p.updated_at,
               p.cooked, p.like_count, p.reply_count, p.reply_to_post_number
        FROM posts p
        WHERE p.topic_id = $1
          AND p.deleted_at IS NULL
          AND p.hidden = false
          AND p.post_type = 1
        ORDER BY p.post_number
        LIMIT $2 OFFSET $3
      SQL

      rows.map { |r| row_to_post(r) }
    end

    def post_count_for_topic(topic_id)
      @conn.exec_params(<<~SQL, [topic_id]).first["count"]
        SELECT COUNT(*) as count FROM posts p
        WHERE p.topic_id = $1
          AND p.deleted_at IS NULL
          AND p.hidden = false
          AND p.post_type = 1
      SQL
    end

    def users
      rows = @conn.exec(<<~SQL)
        SELECT DISTINCT u.id, u.username, u.name, u.title, u.trust_level,
               u.uploaded_avatar_id, u.created_at
        FROM users u
        INNER JOIN posts p ON p.user_id = u.id
        INNER JOIN topics t ON t.id = p.topic_id
        WHERE t.visible = true AND t.deleted_at IS NULL AND t.archetype = 'regular'
          AND p.deleted_at IS NULL AND p.hidden = false AND p.post_type = 1
          AND t.category_id NOT IN (SELECT id FROM categories WHERE read_restricted = true)
      SQL

      rows.map { |r| row_to_user(r) }
    end

    def avatar_uploads(user_ids)
      return {} if user_ids.empty?

      placeholders = user_ids.each_with_index.map { |_, i| "$#{i + 1}" }.join(", ")
      rows = @conn.exec_params(<<~SQL, user_ids)
        SELECT u.id as user_id, u.username, u.uploaded_avatar_id, up.url, up.sha1, up.extension
        FROM users u
        INNER JOIN uploads up ON up.id = u.uploaded_avatar_id
        WHERE u.id IN (#{placeholders})
          AND u.uploaded_avatar_id IS NOT NULL
      SQL

      rows.each_with_object({}) do |r, h|
        h[r["user_id"]] = {
          url: r["url"],
          sha1: r["sha1"],
          extension: r["extension"],
          username: r["username"],
        }
      end
    end

    def tags
      rows = @conn.exec(<<~SQL)
        SELECT tg.id, tg.name, COUNT(tt.topic_id) as topic_count
        FROM tags tg
        INNER JOIN topic_tags tt ON tt.tag_id = tg.id
        INNER JOIN topics t ON t.id = tt.topic_id
        WHERE t.visible = true AND t.deleted_at IS NULL AND t.archetype = 'regular'
          AND t.category_id NOT IN (SELECT id FROM categories WHERE read_restricted = true)
        GROUP BY tg.id, tg.name
        ORDER BY topic_count DESC
      SQL

      rows.map { |r| Models::Tag.new(id: r["id"], name: r["name"], topic_count: r["topic_count"]) }
    end

    def tags_for_topic(topic_id)
      rows = @conn.exec_params(<<~SQL, [topic_id])
        SELECT tg.name
        FROM tags tg
        INNER JOIN topic_tags tt ON tt.tag_id = tg.id
        WHERE tt.topic_id = $1
        ORDER BY tg.name
      SQL

      rows.map { |r| r["name"] }
    end

    def color_scheme
      # Try to get the active color scheme
      row = @conn.exec(<<~SQL).first
        SELECT cs.id
        FROM color_schemes cs
        WHERE cs.via_wizard = true
        ORDER BY cs.id DESC
        LIMIT 1
      SQL

      # Fall back to the default
      scheme_id = row&.dig("id")
      return default_color_scheme unless scheme_id

      colors = @conn.exec_params(<<~SQL, [scheme_id])
        SELECT name, hex FROM color_scheme_colors WHERE color_scheme_id = $1
      SQL

      scheme = default_color_scheme
      colors.each { |c| scheme[c["name"]] = c["hex"] }
      scheme
    end

    private

    def resolve_upload_url(setting_value)
      return nil if setting_value.nil? || setting_value.empty?

      # Setting value might be an upload ID or a URL
      if setting_value =~ /\A\d+\z/
        row = @conn.exec_params("SELECT url FROM uploads WHERE id = $1", [setting_value.to_i]).first
        row&.dig("url")
      else
        setting_value
      end
    end

    def row_to_topic(r)
      Models::Topic.new(
        id: r["id"],
        title: r["title"],
        slug: r["slug"],
        category_id: r["category_id"],
        user_id: r["user_id"],
        created_at: r["created_at"],
        posts_count: r["posts_count"],
        views: r["views"],
        like_count: r["like_count"],
        bumped_at: r["bumped_at"],
        closed: r["closed"],
        archived: r["archived"],
        pinned_at: r["pinned_at"],
        pinned_globally: r["pinned_globally"],
        excerpt: r["excerpt"],
      )
    end

    def row_to_post(r)
      Models::Post.new(
        id: r["id"],
        topic_id: r["topic_id"],
        post_number: r["post_number"],
        user_id: r["user_id"],
        created_at: r["created_at"],
        updated_at: r["updated_at"],
        cooked: r["cooked"],
        like_count: r["like_count"],
        reply_count: r["reply_count"],
        reply_to_post_number: r["reply_to_post_number"],
      )
    end

    def row_to_category(r)
      Models::Category.new(
        id: r["id"],
        name: r["name"],
        slug: r["slug"],
        description: r["description"],
        color: r["color"],
        text_color: r["text_color"],
        parent_category_id: r["parent_category_id"],
        topic_count: r["topic_count"],
        position: r["position"],
        uploaded_logo_id: r["uploaded_logo_id"],
      )
    end

    def row_to_user(r)
      Models::User.new(
        id: r["id"],
        username: r["username"],
        name: r["name"],
        title: r["title"],
        trust_level: r["trust_level"],
        uploaded_avatar_id: r["uploaded_avatar_id"],
        created_at: r["created_at"],
      )
    end

    def build_category_tree(cats)
      by_id = cats.each_with_object({}) { |c, h| h[c.id] = c }

      cats.each do |cat|
        if cat.parent_category_id && (parent = by_id[cat.parent_category_id])
          cat.parent = parent
          parent.subcategories << cat
        end
      end

      cats
    end

    def default_color_scheme
      {
        "primary" => "222222",
        "secondary" => "ffffff",
        "tertiary" => "0088cc",
        "quaternary" => "e45735",
        "header_background" => "ffffff",
        "header_primary" => "333333",
        "highlight" => "ffff4d",
        "danger" => "e45735",
        "success" => "009900",
        "love" => "fa6c8d",
      }
    end
  end
end
