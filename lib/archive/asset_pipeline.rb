# frozen_string_literal: true

require "fileutils"

module Archive
  class AssetPipeline
    def initialize(output_path:, color_scheme: {})
      @output_path = output_path
      @color_scheme = color_scheme
    end

    def generate
      copy_static_assets
      generate_color_scheme_css
    end

    def copy_uploads(uploads_path)
      return unless uploads_path && File.directory?(uploads_path)

      dest = File.join(@output_path, "uploads")
      FileUtils.mkdir_p(dest)
      FileUtils.cp_r(Dir.glob(File.join(uploads_path, "*")), dest)
    end

    private

    def copy_static_assets
      src = File.join(Archive::ROOT, "assets")
      dest = File.join(@output_path, "assets")
      FileUtils.mkdir_p(dest)
      FileUtils.cp_r(Dir.glob(File.join(src, "*")), dest)
    end

    def generate_color_scheme_css
      css = ":root {\n"
      @color_scheme.each do |name, hex|
        css_name = name.tr("_", "-")
        css += "  --#{css_name}: ##{hex};\n"
      end
      css += "}\n"

      path = File.join(@output_path, "assets", "css", "color-scheme.css")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, css)
    end
  end
end
