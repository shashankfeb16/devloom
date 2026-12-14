defmodule DevloomWeb.PublicDocumentationHTML do
  use DevloomWeb, :html

  alias DevloomWeb.DocumentationLive

  def show(assigns) do
    assigns =
      Map.put(
        assigns,
        :inline_images,
        Map.new(Enum.filter(assigns.images, & &1.inline_key), fn image ->
          {image.inline_key,
           %{src: ~p"/shared/docs/#{assigns.token}/images/#{image.id}", name: image.name}}
        end)
      )

    ~H"""
    <main class="mx-auto max-w-4xl px-6 py-12">
      <p class="mb-6 text-sm font-semibold text-blue-700">Devloom · Public document</p>
      <div :if={@page.cover_preset} class="dl-cover" data-cover-preset={@page.cover_preset}></div>
      <img
        :for={image <- @images}
        :if={image.header && !@page.cover_preset}
        class="dl-cover"
        src={~p"/shared/docs/#{@token}/images/#{image.id}"}
        alt={image.name}
      />
      <h1 class="dl-reader-title">{@page.emoji} {@page.title}</h1>
      <DocumentationLive.written_body body={@page.body} members={[]} inline_images={@inline_images} />
      <img
        :for={image <- @images}
        :if={!image.header && is_nil(image.inline_key)}
        class="mt-6 max-w-full"
        src={~p"/shared/docs/#{@token}/images/#{image.id}"}
        alt={image.name}
      />
    </main>
    """
  end
end
