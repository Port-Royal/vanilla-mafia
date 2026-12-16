class Avo::Resources::BroadcastSceneSet < Avo::BaseResource
  self.title = :name
  self.default_view_type = :table
  self.find_record_method = -> {
    query.find_by(slug: id) || query.find(id)
  }

  def fields
    field :id, as: :id
    field :name, as: :text, required: true, sortable: true
    field :slug, as: :text, help: I18n.t("avo.broadcast_scene_set.slug_hint")
    field :theme, as: :text, required: true, sortable: true, help: I18n.t("avo.broadcast_scene_set.theme_hint")
    field :competition_kind, as: :select, include_blank: true, help: I18n.t("avo.broadcast_scene_set.competition_kind_hint"),
                             options: ::Competition::KINDS.values.to_h { |k| [ I18n.t("activerecord.attributes.competition.kinds.#{k}"), k ] }
    field :competition, as: :belongs_to, required: false, help: I18n.t("avo.broadcast_scene_set.competition_hint")
    field :position, as: :number
    field :overview, as: :text, name: I18n.t("avo.broadcast_scene_set.overview"), only_on: :show, as_html: true do
      link_to I18n.t("avo.broadcast_scene_set.overview_link"), main_app.admin_broadcast_scene_set_path(record), class: "underline"
    end
    field :scenes, as: :has_many
  end
end
