# frozen_string_literal: true

module Primer
  module Alpha
    class FileTreeView
      # A file in a file tree.
      class FileNode < TreeView::LeafNode
        status :deprecated

        def initialize(icon_arguments: {}, **system_arguments)
          @icon_arguments = icon_arguments
          super(**system_arguments)
        end
      end
    end
  end
end
