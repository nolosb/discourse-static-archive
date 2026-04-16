# frozen_string_literal: true

module Archive
  ROOT = File.expand_path("..", __dir__)

  autoload :Database, "archive/database"
  autoload :Models, "archive/models"
  autoload :Generator, "archive/generator"
  autoload :Renderer, "archive/renderer"
  autoload :AssetPipeline, "archive/asset_pipeline"
  autoload :LinkRewriter, "archive/link_rewriter"
end
