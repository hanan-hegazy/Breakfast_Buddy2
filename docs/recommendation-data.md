# Recommendation data, and the Firestore setup it needs

The recommender keeps everything it learns in three small places, so the app
never reads the whole `orders` collection on the customer's device.

| Where | What | Who writes it |
| --- | --- | --- |
| `stats/item_pairs` | One document: for every product, the products usually ordered with it (count, confidence, lift). | Admin, from **Profile → Rebuild recommendations** |
| `rec_events` | One document per impression, click or add to cart on a recommendation surface. | The customer's device, best effort |
| `ratings` | One document per customer and product, with 1 to 5 stars. | The customer's device, best effort |
| `products` | `ratingSum`, `ratingCount`, `ratingAvg` kept up to date. | Same write as the rating; the admin rebuild also recomputes them |

## What has to exist in Firestore

### Collections

`stats`, `rec_events` and `ratings` are created on first write; nothing has to
be created by hand.

### Rules

The app has no `firestore.rules` in the repository, so the rules live in the
Firebase console. These three collections are new, and until the rules know
about them every write is refused. Nothing breaks when that happens: the
"goes well with" rows stay hidden, no events are recorded, and a star tap
shows "Could not save your rating."

One way to write them (adjust `isAdmin()` to whatever the project already uses):

```
match /rec_events/{eventId} {
  allow create: if request.auth != null
                && request.resource.data.userId == request.auth.uid;
  allow read: if isAdmin();
  allow update, delete: if false;
}

match /ratings/{ratingId} {
  allow read: if request.auth != null;
  allow create, update: if request.auth != null
                        && request.resource.data.userId == request.auth.uid;
  allow delete: if isAdmin();
}

match /stats/{document} {
  allow read: if request.auth != null;
  allow write: if isAdmin();
}

// The rating writes also touch the product document. If products stay
// admin-only, that write is refused and the rating is still saved on its
// own; run Rebuild recommendations afterwards to move the averages.
match /products/{productId} {
  allow read: if true;
  allow write: if isAdmin()
               || (request.auth != null
                   && request.resource.data.diff(resource.data).affectedKeys()
                        .hasOnly(['ratingSum', 'ratingCount', 'ratingAvg']));
}
```

### Indexes

None are needed. The training read is a single-field order
(`createdAt` descending) and every other read is by document id.

## Running it

1. Sign in as the admin, open **Profile**, tap **Rebuild recommendations**.
   It rebuilds `stats/item_pairs` from the newest 500 orders (cancelled and
   demo orders are skipped) and recomputes the product rating averages.
2. The customer app then shows "Goes well with this" on a product page and
   "Complete your breakfast" in the cart, both read from that one document.
3. Rows stay hidden until the document exists and has at least one pair seen
   in two orders.

## What is deliberately not in the app

Training a real collaborative filtering model is offline work: export
`rec_events` and `ratings`, fit the model in Python, and write the result
back as a per-customer list. The app captures the data that makes that
possible (who was shown what, what they tapped, what they rated) but does not
fit a model on the device.
