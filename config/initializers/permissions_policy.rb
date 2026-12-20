require Rails.root.join("app/middleware/permissions_policy_header")

# Error pages are rendered by the exceptions app inside ShowExceptions, from an exception that went past every
# middleware below it: placed below, the header never reached them. Above it, the header goes out with every response,
# error pages included, and a direct GET /404 still gets one header, since the middleware leaves one already set alone.
Rails.application.config.middleware.insert_before ActionDispatch::ShowExceptions, PermissionsPolicyHeader
