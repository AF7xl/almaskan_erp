# M37 Stripe Complete sandbox candidate

The existing private local Checkout helper accepts --plan complete and reads STRIPE_TEST_COMPLETE_PRICE_ID from the operator's environment. Use a distinct test-only AED 449 recurring inclusive monthly Price after the founder approves the catalog. Standard retains the existing fixed test Price. No price or payment was created remotely.

The durable attempt pins price and amount; a later attempt cannot silently switch plan. Bind requires completed paid test Checkout and independently checks canonical invoice, payment intent, charge and exact plan amount against the provider. The signed worker uses the trusted database binding amount. Local SQL writes base and add-on atomically and refuses wrong amounts and duplicate period grants. Existing Standard remains unchanged. This is not a production Checkout endpoint.

The local acceptance test inserts synthetic evidence only; test both actual sandbox Checkout and signed lifecycle delivery before commercial release. Stripe cash receipts still require independent settlement reconciliation in the founder cash ledger. Hosted secrets, webhook deployment, tax setup, risk event review and owner acceptance are not performed by this candidate.
