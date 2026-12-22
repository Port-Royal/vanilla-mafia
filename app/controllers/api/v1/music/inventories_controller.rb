# The keys in this device's library, replacing the set it reported before; answers the tracks still to download.
class Api::V1::Music::InventoriesController < Api::V1::Music::BaseController
  rescue_from(::Music::InventoryService::TooLarge) do |error|
    render_error(:unprocessable_content, "inventory_too_large", error.message, { limit: ::Music::InventoryService::MAX_KEYS })
  end
  rescue_from(::Music::InventoryService::Invalid) do |error|
    render_error(:unprocessable_content, "inventory_invalid", error.message, { index: error.index, key: error.key })
  end

  def update
    keys = params[:keys]
    return render_bad_request unless keys.is_a?(Array)

    result = ::Music::InventoryService.call(current_api_token, keys)
    render json: { reported: result.reported, missing: result.missing.map { Api::V1::MusicSerializer.track(it) } }
  end
end
