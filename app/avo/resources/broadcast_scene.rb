class Avo::Resources::BroadcastScene < Avo::BaseResource
  self.title = :name
  self.visible_on_sidebar = false

  def fields
    field :id, as: :id
    field :broadcast_scene_set, as: :belongs_to
    field :name, as: :text, required: true
    field :slug, as: :text, help: I18n.t("avo.broadcast_scene.slug_hint")
    field :position, as: :number, sortable: true, help: I18n.t("avo.broadcast_scene.position_hint")
    field :title, as: :text, help: I18n.t("avo.broadcast_scene.text_hint")
    field :subtitle, as: :text
    field :body, as: :textarea, help: I18n.t("avo.broadcast_scene.text_hint")
    field :background, as: :file, accept: "image/jpeg,image/png,image/webp",
                       help: I18n.t("avo.broadcast_scene.background_hint")
    field :obs_url, as: :text, name: I18n.t("avo.broadcast_scene.obs_url"), only_on: :show, as_html: true do
      url = main_app.broadcast_scene_url(record.broadcast_scene_set.slug, record.slug)
      link_to url, url, target: "_blank", rel: "noopener"
    end
  end
end
