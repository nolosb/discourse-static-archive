# frozen_string_literal: true

module Archive
  module Models
    Topic = Struct.new(
      :id, :title, :slug, :category_id, :user_id, :created_at, :posts_count,
      :views, :like_count, :bumped_at, :closed, :archived, :pinned_at,
      :pinned_globally, :tags, :category, :user, :excerpt,
      keyword_init: true
    ) do
      def url
        "/t/#{slug}/#{id}"
      end

      def pinned_globally?
        pinned_globally == true || pinned_globally == "t"
      end

      def pinned_in_category?
        !pinned_at.nil? && !pinned_globally?
      end

      # Whether this topic should show as pinned in a given listing context.
      # category_id: nil means global/latest list, integer means category page.
      def pinned_in?(listing_category_id:)
        if pinned_globally?
          true
        elsif pinned_in_category?
          listing_category_id && listing_category_id == category_id
        else
          false
        end
      end

      def closed?
        closed
      end

      def archived?
        archived
      end
    end

    Post = Struct.new(
      :id, :topic_id, :post_number, :user_id, :created_at, :updated_at,
      :cooked, :like_count, :reply_count, :reply_to_post_number, :user,
      keyword_init: true
    ) do
      def url(topic_slug)
        "/t/#{topic_slug}/#{topic_id}/#{post_number}"
      end

      def op?
        post_number == 1
      end
    end

    Category = Struct.new(
      :id, :name, :slug, :description, :color, :text_color,
      :parent_category_id, :topic_count, :position, :uploaded_logo_id,
      :subcategories, :parent,
      keyword_init: true
    ) do
      def initialize(**kwargs)
        super
        self.subcategories ||= []
      end

      def url
        if parent
          "/c/#{parent.slug}/#{slug}/#{id}"
        else
          "/c/#{slug}/#{id}"
        end
      end

      def top_level?
        parent_category_id.nil?
      end
    end

    User = Struct.new(
      :id, :username, :name, :title, :trust_level, :uploaded_avatar_id,
      :created_at, :avatar_url,
      keyword_init: true
    ) do
      def url
        "/u/#{username}"
      end

      def display_name
        name.nil? || name.empty? ? username : name
      end

      def avatar_letter
        (username || "?")[0].upcase
      end

      def avatar_color
        # Generate a consistent color from the username
        hash = username.to_s.chars.sum(&:ord)
        colors = %w[
          E04136 E8611A F0A523 67B03A 3AB5E6
          6571E0 BD78D7 ED6498 97BF64 47BDB5
        ]
        colors[hash % colors.length]
      end
    end

    Tag = Struct.new(:id, :name, :topic_count, keyword_init: true) do
      def url
        "/tag/#{name}"
      end
    end

    SiteSettings = Struct.new(
      :title, :site_description, :logo_url, :favicon_url,
      keyword_init: true
    ) do
      def initialize(**kwargs)
        super
        self.title ||= "Discourse Archive"
        self.site_description ||= ""
      end
    end
  end
end
