class Avo::Resources::BroadcastStyle < Avo::BaseResource
  self.title = :name
  self.default_view_type = :table
  self.find_record_method = -> {
    query.find_by(slug: id) || query.find(id)
  }
  self.index_query = -> {
    query.ordered
  }

  def fields
    field :id, as: :id
    field :name, as: :text, required: true, sortable: true
    field :slug, as: :text, help: I18n.t("avo.broadcast_style.slug_hint")
    field :position, as: :number, sortable: true
    field :fallback, as: :boolean, help: I18n.t("avo.broadcast_style.fallback_hint")
    field :files, as: :files, view_type: :list, help: I18n.t("avo.broadcast_style.files_hint"),
                  accept: ::BroadcastStyle::CONTENT_TYPES.keys.map { |extension| ".#{extension}" }.join(",")
    # The scenes are switched on and previewed on the broadcast page, which shows whichever style is on air.
    field :scenes, as: :text, only_on: :show, as_html: true do
      safe_join([ record.scene_names.join(", "), tag.br,
                  link_to(I18n.t("avo.broadcast_style.settings_link"), main_app.admin_broadcast_settings_path, class: "underline") ])
    end
  end
end
