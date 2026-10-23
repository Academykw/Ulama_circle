/**
 * Ulama Circle Cloud Functions (2nd gen).
 *
 *  - sendTopicNotification  (callable, admin-only) — push to an FCM topic and
 *      save it to `announcements` (the in-app bell inbox reads that);
 *      backs the admin panel's "Notifications" module.
 *  - incrementPlayCount     (callable) — bump a lecture's playCount + its
 *      scholar's totalViews. O(1); safe to call on every play.
 *  - onLectureWritten       (trigger) — keep sheikh.lectureCount accurate.
 *  - onRecitationWritten    (trigger) — keep reciter.surahCount accurate.
 */

const { onCall, onRequest, HttpsError } = require("firebase-functions/v2/https");
const {
  onDocumentWritten,
  onDocumentCreated,
} = require("firebase-functions/v2/firestore");
const { onMessagePublished } = require("firebase-functions/v2/pubsub");
const logger = require("firebase-functions/logger");
const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore, FieldValue, Timestamp } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");
const crypto = require("crypto");
const { google } = require("googleapis");

initializeApp();
const db = getFirestore();
const inc = (n) => FieldValue.increment(n || 1);
const playAuth = new google.auth.GoogleAuth({
  scopes: ["https://www.googleapis.com/auth/androidpublisher"],
});
const play = google.androidpublisher({ version: "v3", auth: playAuth });
const playPackageName = "com.ulama.circle.lectures";
const premiumProducts = new Set([
  "premium_weekly",
  "premium_monthly",
  "premium_yearly",
]);
const admobKeyUrl = "https://www.gstatic.com/admob/reward/verifier-keys.json";
let admobKeyCache = { fetchedAt: 0, keys: new Map() };

function tokenHash(token) {
  return crypto.createHash("sha256").update(token).digest("hex");
}

function activePlayEntitlement(purchase) {
  const states = new Set([
    "SUBSCRIPTION_STATE_ACTIVE",
    "SUBSCRIPTION_STATE_IN_GRACE_PERIOD",
    // Cancellation stops renewal, not access already paid through expiryTime.
    "SUBSCRIPTION_STATE_CANCELED",
  ]);
  const lineItems = purchase.lineItems || [];
  const expiry = lineItems
    .map((item) => new Date(item.expiryTime || 0))
    .filter((date) => !Number.isNaN(date.getTime()))
    .sort((a, b) => b.getTime() - a.getTime())[0] || null;
  const productId = lineItems.find((item) => premiumProducts.has(item.productId))
    ?.productId || "";
  return {
    active: Boolean(
      productId &&
      expiry &&
      expiry.getTime() > Date.now() &&
      states.has(purchase.subscriptionState),
    ),
    expiry,
    productId,
  };
}

async function getPlaySubscription(purchaseToken) {
  const response = await play.purchases.subscriptionsv2.get({
    packageName: playPackageName,
    token: purchaseToken,
  });
  return response.data;
}

const rtdnTypeNames = {
  1: "RECOVERED",
  2: "RENEWED",
  3: "CANCELED",
  4: "PURCHASED",
  5: "ON_HOLD",
  6: "IN_GRACE_PERIOD",
  7: "RESTARTED",
  8: "PRICE_CHANGE_CONFIRMED",
  9: "DEFERRED",
  10: "PAUSED",
  11: "PAUSE_SCHEDULE_CHANGED",
  12: "REVOKED",
  13: "EXPIRED",
  19: "PRICE_STEP_UP_UPDATED",
  20: "PENDING_PURCHASE_CANCELED",
  22: "PRICE_STEP_UP_CONSENT_UPDATED",
};

function latestOrderId(purchase) {
  return purchase.latestOrderId ||
    purchase.subscribeWithGoogleInfo?.latestSuccessfulOrderId || "";
}

function moneyMicros(money) {
  if (!money) return 0;
  return Number(money.units || 0) * 1000000 +
    Math.round(Number(money.nanos || 0) / 1000);
}

function orderIsRefunded(state) {
  return String(state || "").includes("REFUND");
}

// Store authoritative order amounts and update a small per-currency rollup.
// The order API already accounts for discounts, taxes, fees and refunds, so
// the admin never estimates revenue from client-visible catalogue prices.
async function syncBillingOrder(uid, purchaseToken, purchase) {
  const orderId = latestOrderId(purchase);
  if (!orderId) return null;

  const response = await play.orders.get({
    packageName: playPackageName,
    orderId,
  });
  const order = response.data;
  const productId = order.lineItems?.find((item) =>
    premiumProducts.has(item.productId))?.productId ||
    activePlayEntitlement(purchase).productId;
  const currency = order.developerRevenueInBuyerCurrency?.currencyCode ||
    order.total?.currencyCode || "UNKNOWN";
  const grossMicros = moneyMicros(order.total);
  const taxMicros = moneyMicros(order.tax);
  const developerRevenueMicros = moneyMicros(
    order.developerRevenueInBuyerCurrency,
  );
  const orderRef = db.collection("billing_orders").doc(orderId);
  const summaryRef = db.collection("billing_stats").doc(currency);

  await db.runTransaction(async (tx) => {
    const previousSnap = await tx.get(orderRef);
    const previous = previousSnap.data() || {};
    const summarySnap = await tx.get(summaryRef);
    const summary = summarySnap.data() || {};
    const wasRefunded = orderIsRefunded(previous.state);
    const isRefunded = orderIsRefunded(order.state);
    const wasReportable = previousSnap.exists && previous.isTestPurchase !== true;
    const isReportable = !purchase.testPurchase;

    tx.set(orderRef, {
      uid,
      orderId,
      purchaseTokenHash: tokenHash(purchaseToken),
      productId,
      state: order.state || "STATE_UNSPECIFIED",
      currency,
      grossMicros,
      taxMicros,
      developerRevenueMicros,
      regionCode: purchase.regionCode || "",
      isTestPurchase: Boolean(purchase.testPurchase),
      createdAt: order.createTime
        ? Timestamp.fromDate(new Date(order.createTime))
        : FieldValue.serverTimestamp(),
      lastEventAt: order.lastEventTime
        ? Timestamp.fromDate(new Date(order.lastEventTime))
        : FieldValue.serverTimestamp(),
      syncedAt: FieldValue.serverTimestamp(),
    }, { merge: true });

    tx.set(summaryRef, {
      currency,
      grossMicros: (summary.grossMicros || 0) -
        (wasReportable ? previous.grossMicros || 0 : 0) +
        (isReportable ? grossMicros : 0),
      taxMicros: (summary.taxMicros || 0) -
        (wasReportable ? previous.taxMicros || 0 : 0) +
        (isReportable ? taxMicros : 0),
      developerRevenueMicros: (summary.developerRevenueMicros || 0) -
        (wasReportable ? previous.developerRevenueMicros || 0 : 0) +
        (isReportable ? developerRevenueMicros : 0),
      orderCount: (summary.orderCount || 0) - (wasReportable ? 1 : 0) +
        (isReportable ? 1 : 0),
      refundedOrderCount: (summary.refundedOrderCount || 0) +
        (isReportable && isRefunded ? 1 : 0) -
        (wasReportable && wasRefunded ? 1 : 0),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  });
  return orderId;
}

async function recordBillingEvent({
  id,
  uid,
  source,
  type,
  purchase,
  orderId,
  eventTime,
}) {
  const entitlement = activePlayEntitlement(purchase);
  await db.collection("billing_events").doc(id).set({
    uid,
    source,
    type,
    orderId: orderId || "",
    productId: entitlement.productId,
    subscriptionState: purchase.subscriptionState || "",
    active: entitlement.active,
    expiryTime: entitlement.expiry
      ? Timestamp.fromDate(entitlement.expiry)
      : null,
    eventTime: eventTime
      ? Timestamp.fromDate(new Date(Number(eventTime)))
      : FieldValue.serverTimestamp(),
    createdAt: FieldValue.serverTimestamp(),
  }, { merge: true });
}

async function admobKeys() {
  if (Date.now() - admobKeyCache.fetchedAt < 24 * 60 * 60 * 1000 &&
      admobKeyCache.keys.size > 0) {
    return admobKeyCache.keys;
  }
  const response = await fetch(admobKeyUrl);
  if (!response.ok) throw new Error(`AdMob key server returned ${response.status}`);
  const payload = await response.json();
  const keys = new Map(
    (payload.keys || []).map((key) => [String(key.keyId), key.pem]),
  );
  if (keys.size === 0) throw new Error("AdMob key server returned no keys");
  admobKeyCache = { fetchedAt: Date.now(), keys };
  return keys;
}

async function verifyAdmobRequest(req) {
  // AdMob signs the untouched query bytes before `&signature=`. Parsing and
  // rebuilding the query can change escaping/order and invalidate real calls.
  const rawQuery = (req.originalUrl.split("?", 2)[1] || "");
  const marker = "&signature=";
  const signatureAt = rawQuery.indexOf(marker);
  const keyMarker = "&key_id=";
  if (signatureAt < 0) throw new Error("Missing signature");
  const keyAt = rawQuery.indexOf(keyMarker, signatureAt + marker.length);
  if (keyAt < 0) throw new Error("Missing key id");

  const content = rawQuery.slice(0, signatureAt);
  const signature = decodeURIComponent(
    rawQuery.slice(signatureAt + marker.length, keyAt),
  );
  const keyId = decodeURIComponent(rawQuery.slice(keyAt + keyMarker.length));
  const keys = await admobKeys();
  const pem = keys.get(keyId);
  if (!pem) throw new Error("Unknown AdMob verification key");
  const valid = crypto.verify(
    "sha256",
    Buffer.from(content, "utf8"),
    pem,
    Buffer.from(signature, "base64url"),
  );
  if (!valid) throw new Error("Invalid AdMob signature");
}

function lagosDay(timestamp) {
  const raw = Number(timestamp);
  const millis = raw > 100000000000000 ? Math.floor(raw / 1000) : raw;
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "Africa/Lagos",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date(millis));
}

async function applyPlayEntitlement(uid, purchaseToken, purchase) {
  const hash = tokenHash(purchaseToken);
  const entitlement = activePlayEntitlement(purchase);
  const mappingRef = db.collection("play_purchases").doc(hash);
  const userRef = db.collection("users").doc(uid);

  await db.runTransaction(async (tx) => {
    const mapping = await tx.get(mappingRef);
    if (mapping.exists && mapping.get("uid") !== uid) {
      throw new HttpsError(
        "already-exists",
        "This Play purchase is already linked to another account.",
      );
    }

    tx.set(mappingRef, {
      uid,
      purchaseToken,
      productId: entitlement.productId,
      subscriptionState: purchase.subscriptionState || "",
      expiryTime: entitlement.expiry
        ? Timestamp.fromDate(entitlement.expiry)
        : null,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });

    tx.set(userRef, {
      isPremium: entitlement.active,
      premiumExpiresAt: entitlement.expiry
        ? Timestamp.fromDate(entitlement.expiry)
        : FieldValue.delete(),
      premiumProductId: entitlement.productId,
      premiumSource: entitlement.productId,
      premiumPurchaseTokenHash: hash,
    }, { merge: true });
  });
  return entitlement;
}

async function assertAdmin(auth) {
  if (!auth) {
    throw new HttpsError("unauthenticated", "Sign in required.");
  }
  const doc = await db.collection("admins").doc(auth.uid).get();
  if (!doc.exists) {
    throw new HttpsError("permission-denied", "Admins only.");
  }
}

function authTimestamp(value) {
  if (!value) return null;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? null : Timestamp.fromDate(date);
}

function timestampMillis(value, fallback) {
  if (value && typeof value.toMillis === "function") return value.toMillis();
  return fallback ? fallback.toMillis() : null;
}

// Authentication owns the account list; Firestore only owns app profile and
// entitlement data. Reading Auth here also recovers legacy registered users
// whose profile document was never created or lacks the isGuest field.
exports.listAdminUsers = onCall({ invoker: "public" }, async (req) => {
  await assertAdmin(req.auth);

  const requestedSize = Number(req.data?.pageSize) || 100;
  const pageSize = Math.min(Math.max(Math.trunc(requestedSize), 1), 100);
  const pageToken = typeof req.data?.pageToken === "string"
    ? req.data.pageToken
    : undefined;
  const page = await getAuth().listUsers(pageSize, pageToken);
  const registered = page.users.filter(
    (user) => Boolean(user.email) || user.providerData.length > 0,
  );
  const refs = registered.map((user) => db.collection("users").doc(user.uid));
  const snapshots = refs.length > 0 ? await db.getAll(...refs) : [];
  const batch = db.batch();

  const users = registered.map((user, index) => {
    const profile = snapshots[index]?.data() || {};
    const authCreatedAt = authTimestamp(user.metadata.creationTime);
    const authLastActiveAt = authTimestamp(user.metadata.lastSignInTime);
    const displayName = profile.displayName || user.displayName ||
      user.email?.split("@")[0] || user.phoneNumber || "User";
    const email = user.email || profile.email || "";
    const backfill = { displayName, email, isGuest: false };
    if (!profile.createdAt && authCreatedAt) backfill.createdAt = authCreatedAt;
    if (!profile.lastActiveAt && authLastActiveAt) {
      backfill.lastActiveAt = authLastActiveAt;
    }
    batch.set(refs[index], backfill, { merge: true });

    return {
      uid: user.uid,
      displayName,
      email,
      isPremium: profile.isPremium === true,
      premiumSource: profile.premiumSource || "",
      premiumExpiresAt: timestampMillis(profile.premiumExpiresAt, null),
      createdAt: timestampMillis(profile.createdAt, authCreatedAt),
      lastActiveAt: timestampMillis(profile.lastActiveAt, authLastActiveAt),
    };
  });

  if (refs.length > 0) await batch.commit();
  return { users, nextPageToken: page.pageToken || null };
});

// Rolls up a daily counter in stats_daily/{YYYY-MM-DD} for the time-series chart.
async function bumpDaily(field) {
  const key = new Date().toISOString().slice(0, 10);
  await db.collection("stats_daily").doc(key).set(
    { date: key, [field]: inc(1) },
    { merge: true },
  );
}

// Per-lecture daily rollup — powers "top lectures this week / today". One tiny
// doc per lecture per day; the admin sums the last N days client-side.
async function bumpLectureDaily(lectureId, title, sheikhName) {
  const key = new Date().toISOString().slice(0, 10);
  await db
    .collection("lecture_stats_daily")
    .doc(`${key}__${lectureId}`)
    .set(
      {
        date: key,
        lectureId,
        title: title || "",
        sheikhName: sheikhName || "",
        plays: inc(1),
      },
      { merge: true },
    );
}

exports.sendTopicNotification = onCall({ invoker: "public" }, async (req) => {
  await assertAdmin(req.auth);
  const { topic, title, body, type } = req.data || {};
  if (!topic || !title) {
    throw new HttpsError("invalid-argument", "topic and title are required.");
  }

  // Persist the announcement FIRST so the in-app inbox is the source of truth:
  // a push can be missed (permissions off, swiped away, app never opened, new
  // device), but the doc is always there for the bell to read.
  const ref = await db.collection("announcements").add({
    title,
    body: body || "",
    type: type || "general",
    topic,
    createdAt: FieldValue.serverTimestamp(),
    sentBy: req.auth.uid,
  });

  // The push carries the doc id so the client can de-duplicate the copy it
  // records from FCM against the one it reads from Firestore.
  let messageId = null;
  try {
    messageId = await getMessaging().send({
      topic,
      notification: { title, body: body || "" },
      data: { type: type || "general", announcementId: ref.id },
      android: { priority: "high" },
    });
  } catch (e) {
    // The announcement is already saved, so the message still reaches the inbox.
    // Surface the push failure to the admin instead of failing the whole send.
    return { announcementId: ref.id, messageId: null, pushError: String(e) };
  }
  return { announcementId: ref.id, messageId };
});

// Verifies a Play subscription before granting anything. The mobile app sends
// the Play purchase token, never entitlement fields; only the Admin SDK writes
// Premium to users/{uid}.
exports.verifyPlaySubscription = onCall({ invoker: "public" }, async (req) => {
  if (!req.auth) {
    throw new HttpsError("unauthenticated", "Sign in required.");
  }
  if (req.auth.token.firebase?.sign_in_provider === "anonymous") {
    throw new HttpsError(
      "failed-precondition",
      "Create an account before subscribing.",
    );
  }

  const { purchaseToken, productId } = req.data || {};
  if (!purchaseToken || !premiumProducts.has(productId)) {
    throw new HttpsError(
      "invalid-argument",
      "A valid purchase token and Premium product are required.",
    );
  }

  let purchase;
  try {
    purchase = await getPlaySubscription(purchaseToken);
  } catch (error) {
    logger.error("Play subscription verification failed", error);
    throw new HttpsError(
      "failed-precondition",
      "Google Play could not verify this subscription.",
    );
  }

  const verifiedProduct = (purchase.lineItems || [])
    .some((item) => item.productId === productId);
  if (!verifiedProduct) {
    throw new HttpsError(
      "permission-denied",
      "The verified product does not match this purchase.",
    );
  }

  const entitlement = await applyPlayEntitlement(
    req.auth.uid,
    purchaseToken,
    purchase,
  );
  let orderId = null;
  try {
    orderId = await syncBillingOrder(req.auth.uid, purchaseToken, purchase);
  } catch (error) {
    // Entitlement verification must still succeed if the newer Orders API is
    // unavailable or its Play Console permission has not propagated yet.
    logger.error("Could not sync verified Play order", error);
  }
  const eventFingerprint = crypto.createHash("sha256").update([
    tokenHash(purchaseToken),
    purchase.subscriptionState || "",
    entitlement.expiry?.toISOString() || "",
    orderId || "",
  ].join("|")).digest("hex").slice(0, 32);
  await recordBillingEvent({
    id: `verification_${eventFingerprint}`,
    uid: req.auth.uid,
    source: "CLIENT_VERIFICATION",
    type: "VERIFIED",
    purchase,
    orderId,
  });
  return {
    active: entitlement.active,
    productId: entitlement.productId,
    expiresAt: entitlement.expiry?.toISOString() || null,
  };
});

// Google Play publishes lifecycle changes here after the Play Console topic is
// connected. Always re-query the Developer API; an RTDN is only a prompt to
// refresh, never proof of entitlement by itself.
exports.onPlayBillingNotification = onMessagePublished(
  { topic: "play-billing-rtdn", maxInstances: 3 },
  async (event) => {
    let payload;
    try {
      payload = event.data.message.json;
    } catch (error) {
      logger.error("Play RTDN payload was not JSON", error);
      return;
    }
    const notification = payload?.subscriptionNotification;
    const purchaseToken = notification?.purchaseToken;
    if (payload?.packageName !== playPackageName || !purchaseToken) return;

    const messageId = event.data.message.messageId || event.id;
    const eventRef = db.collection("billing_events").doc(`rtdn_${messageId}`);
    if ((await eventRef.get()).exists) return;

    const hash = tokenHash(purchaseToken);
    const mappingRef = db.collection("play_purchases").doc(hash);
    const mapping = await mappingRef.get();
    if (!mapping.exists) {
      logger.warn("Play RTDN has no linked Ulama Circle user", { hash });
      return;
    }

    let purchase;
    try {
      purchase = await getPlaySubscription(purchaseToken);
    } catch (error) {
      logger.error("Play RTDN refresh failed", { hash, error });
      throw error;
    }
    const entitlement = activePlayEntitlement(purchase);
    const uid = mapping.get("uid");
    const userRef = db.collection("users").doc(uid);

    await db.runTransaction(async (tx) => {
      const user = await tx.get(userRef);
      tx.set(mappingRef, {
        productId: entitlement.productId,
        subscriptionState: purchase.subscriptionState || "",
        expiryTime: entitlement.expiry
          ? Timestamp.fromDate(entitlement.expiry)
          : null,
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });

      // An older token can notify after an upgrade/re-subscribe. It may update
      // its own audit record but must never overwrite the user's newer token.
      if (!user.exists) return;
      if (user.get("premiumPurchaseTokenHash") !== hash) return;
      tx.set(userRef, {
        isPremium: entitlement.active,
        premiumExpiresAt: entitlement.expiry
          ? Timestamp.fromDate(entitlement.expiry)
          : FieldValue.delete(),
        premiumProductId: entitlement.productId,
        premiumSource: entitlement.productId,
      }, { merge: true });
    });

    let orderId = null;
    try {
      orderId = await syncBillingOrder(uid, purchaseToken, purchase);
    } catch (error) {
      logger.error("Could not sync RTDN Play order", { hash, error });
    }
    await recordBillingEvent({
      id: `rtdn_${messageId}`,
      uid,
      source: "PLAY_RTDN",
      type: rtdnTypeNames[notification.notificationType] ||
        `TYPE_${notification.notificationType || "UNKNOWN"}`,
      purchase,
      orderId,
      eventTime: payload.eventTimeMillis,
    });
  },
);

// AdMob calls this endpoint directly after a rewarded ad. The client callback
// only improves UX; quota is granted here after ECDSA verification and a
// replay-safe Firestore transaction.
exports.admobRewardedCallback = onRequest(
  { invoker: "public", maxInstances: 3 },
  async (req, res) => {
    try {
      const configuredAdUnit = (process.env.ADMOB_REWARDED_AD_UNIT_ID || "")
        .split("/")
        .pop();
      if (!configuredAdUnit) {
        res.status(503).send("Rewarded ads are not configured");
        return;
      }
      await verifyAdmobRequest(req);

      const uid = String(req.query.user_id || "");
      const transactionId = String(req.query.transaction_id || "");
      const timestamp = String(req.query.timestamp || "");
      const adUnit = String(req.query.ad_unit || "");
      const customData = String(req.query.custom_data || "");
      if (!uid || !/^[A-Za-z0-9_-]{6,128}$/.test(transactionId) ||
          !timestamp || adUnit !== configuredAdUnit ||
          customData !== "download_bonus") {
        res.status(400).send("Invalid reward parameters");
        return;
      }

      const day = lagosDay(timestamp);
      const rewardRef = db.collection("admob_rewards").doc(transactionId);
      const userRef = db.collection("users").doc(uid);
      const quotaRef = userRef.collection("quota").doc(day);
      await db.runTransaction(async (tx) => {
        const [reward, user, quota] = await Promise.all([
          tx.get(rewardRef),
          tx.get(userRef),
          tx.get(quotaRef),
        ]);
        if (reward.exists) return;

        const userData = user.data() || {};
        const expiry = userData.premiumExpiresAt?.toDate?.() || null;
        const hasPremium = userData.isPremium === true &&
          (!expiry || expiry.getTime() > Date.now());
        const quotaData = quota.data() || {};
        const bonus = quotaData.bonus || 0;
        const canGrant = user.exists && userData.isGuest === false &&
          !hasPremium && bonus < 3;

        tx.create(rewardRef, {
          uid,
          day,
          adUnit,
          granted: canGrant,
          receivedAt: FieldValue.serverTimestamp(),
        });
        if (!canGrant) return;
        tx.set(quotaRef, {
          count: quotaData.count || 0,
          bonus: bonus + 1,
        }, { merge: true });
      });
      res.status(200).send("OK");
    } catch (error) {
      logger.error("Rejected AdMob SSV callback", error);
      res.status(400).send("Invalid callback");
    }
  },
);

exports.incrementPlayCount = onCall({ invoker: "public" }, async (req) => {
  if (!req.auth) {
    throw new HttpsError("unauthenticated", "Sign in required.");
  }
  const { lectureId } = req.data || {};
  if (!lectureId) {
    throw new HttpsError("invalid-argument", "lectureId is required.");
  }
  const lectureRef = db.collection("lectures").doc(lectureId);
  const snap = await lectureRef.get();
  if (!snap.exists) return { ok: false };
  await lectureRef.update({ playCount: inc(1) });
  const sheikhId = snap.get("sheikhId");
  if (sheikhId) {
    await db.collection("sheikhs").doc(sheikhId).set({ totalViews: inc(1) }, { merge: true });
  }
  await bumpDaily("plays");
  await bumpLectureDaily(lectureId, snap.get("title"), snap.get("sheikhName"));
  return { ok: true };
});

exports.incrementRecitationListen = onCall({ invoker: "public" }, async (req) => {
  if (!req.auth) {
    throw new HttpsError("unauthenticated", "Sign in required.");
  }
  const { recitationId } = req.data || {};
  if (!recitationId) {
    throw new HttpsError("invalid-argument", "recitationId is required.");
  }
  const ref = db.collection("recitations").doc(recitationId);
  const snap = await ref.get();
  if (!snap.exists) return { ok: false };
  await ref.update({ listenCount: inc(1) });
  const reciterId = snap.get("reciterId");
  if (reciterId) {
    await db.collection("reciters").doc(reciterId).set({ listenCount: inc(1) }, { merge: true });
  }
  await bumpDaily("listens");
  return { ok: true };
});

// Keep the scholar's lecture count in sync (aggregate — cheap).
exports.onLectureWritten = onDocumentWritten("lectures/{id}", async (event) => {
  const before = event.data.before.exists ? event.data.before.data() : null;
  const after = event.data.after.exists ? event.data.after.data() : null;
  const sheikhIds = new Set();
  if (before && before.sheikhId) sheikhIds.add(before.sheikhId);
  if (after && after.sheikhId) sheikhIds.add(after.sheikhId);
  for (const sid of sheikhIds) {
    const agg = await db.collection("lectures").where("sheikhId", "==", sid).count().get();
    await db.collection("sheikhs").doc(sid).set(
      { lectureCount: agg.data().count },
      { merge: true },
    );
  }
});

// Count new users per day for the growth chart (guests included; registered
// users tracked separately in newRegistered).
exports.onUserCreated = onDocumentCreated("users/{uid}", async (event) => {
  const data = event.data ? event.data.data() : null;
  const key = new Date().toISOString().slice(0, 10);
  const fields = { date: key, newUsers: inc(1) };
  if (data && data.isGuest === false) fields.newRegistered = inc(1);
  await db.collection("stats_daily").doc(key).set(fields, { merge: true });
});

// Keep the reciter's surah count in sync.
exports.onRecitationWritten = onDocumentWritten("recitations/{id}", async (event) => {
  const before = event.data.before.exists ? event.data.before.data() : null;
  const after = event.data.after.exists ? event.data.after.data() : null;
  const reciterIds = new Set();
  if (before && before.reciterId) reciterIds.add(before.reciterId);
  if (after && after.reciterId) reciterIds.add(after.reciterId);
  for (const rid of reciterIds) {
    const agg = await db.collection("recitations").where("reciterId", "==", rid).count().get();
    await db.collection("reciters").doc(rid).set(
      { surahCount: agg.data().count },
      { merge: true },
    );
  }
});
