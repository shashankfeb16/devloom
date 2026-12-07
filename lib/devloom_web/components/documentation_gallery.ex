defmodule DevloomWeb.DocumentationGallery do
  use DevloomWeb, :html
  alias Devloom.Documentation.Templates
  embed_templates "documentation_gallery/*"
end
