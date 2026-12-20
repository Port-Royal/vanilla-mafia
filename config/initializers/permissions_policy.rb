require Rails.root.join("app/middleware/permissions_policy_header")

# Error pages are rendered by the exceptions app inside ShowExceptions, from an exception that went past every
# middleware below it: placed below, the header never reached them. Above it, the header goes out with every response,
# error pages included. A direct GET /404 is an ordinary request and passes through the middleware once, like any page.
Rails.application.config.middleware.insert_before ActionDispatch::ShowExceptions, PermissionsPolicyHeader
