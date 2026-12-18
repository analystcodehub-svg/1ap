/**
 * Firebase Cloud Functions – SajniRe
 * ─────────────────────────────────────────────────────────────────────────────
 * DEPLOY COMMAND (from /functions directory):
 *   npm install
 *   firebase deploy --only functions
 *
 * SETUP:
 *   firebase init functions  (choose JavaScript / Node 18)
 *   npm install firebase-admin firebase-functions
 * ─────────────────────────────────────────────────────────────────────────────
 */

const admin = require("firebase-admin");
const functions = require("firebase-functions");

admin.initializeApp({
  databaseURL: "https://zegochat-c44b0.asia-southeast1.firebasedatabase.app",
});

const db = admin.firestore();
const messaging = admin.messaging();

// ─────────────────────────────────────────────────────────────────────────────
// HELPER: Send FCM Data-Only Message (silent push — wakes the background handler)
// ─────────────────────────────────────────────────────────────────────────────

/**
 * Sends a high-priority FCM *data* message (no notification block).
 * This silently wakes the app's background isolate so flutter_callkit_incoming
 * can display the native call screen / ringtone even when the app is killed.
 */
async function sendFcmMessage(fcmToken, data, notificationPayload = null, isCall = false) {
  const message = {
    token: fcmToken,
    data: data, // All string values
    android: {
      priority: "high", // Required to wake killed app on Android
    },
    apns: {
      headers: {
        "apns-priority": "10",       // High priority on iOS
        "apns-push-type": "voip",    // Required for CallKit on iOS
      },
    },
  };

  // Only expire calls after 30 seconds. Messages should not expire.
  if (isCall) {
    message.android.ttl = 30 * 1000;
  }

  if (notificationPayload) {
    message.notification = notificationPayload;
    if (isCall) {
      // Calls use their specific channel for ringtone/fullscreen
      message.android.notification = {
        channelId: "calls_channel",
        sound: "default",
        defaultSound: true,
        priority: "max",
        visibility: "public",
      };
    }
    // For messages, no channelId → Android uses the default from AndroidManifest.xml (messages_channel)
  }

  try {
    const response = await messaging.send(message);
    functions.logger.info("FCM sent successfully:", response);
    return response;
  } catch (error) {
    functions.logger.error("FCM send error:", error);
    throw error;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CLOUD FUNCTION 1: onCallInitiated
// Triggered when a new document is created in the `calls` collection.
// ─────────────────────────────────────────────────────────────────────────────

exports.onCallInitiated = functions.region("asia-south1").database
  .instance('zegochat-c44b0')
  .ref("calls/{callId}")
  .onCreate(async (snap, context) => {
    const callData = snap.val();
    const callId = context.params.callId;

    const receiverId = callData.receiverId; // Expert's nickname (lowercase)
    const callerId   = callData.callerId;   // Caller's nickname (lowercase)

    functions.logger.info(`[onCallInitiated] callId=${callId}, receiver=${receiverId}, caller=${callerId}`);

    if (!receiverId || !callerId) {
      functions.logger.warn("Missing receiverId or callerId — aborting.");
      return null;
    }

    // ── Ultra-Fast Parallel Lookups (< 100ms) ───────────────────────────
    // Run receiver lookups, block check, and RTDB presence concurrently
    const [receiverExpertDoc, receiverUserDoc, blockedDoc, statusSnap] = await Promise.all([
      db.collection("experts").doc(receiverId).get().catch((err) => {
        functions.logger.error("Error fetching expert doc:", err);
        return null;
      }),
      db.collection("users").doc(receiverId).get().catch((err) => {
        functions.logger.error("Error fetching user doc:", err);
        return null;
      }),
      db.collection("blocked_users").doc(receiverId).get().catch((err) => {
        functions.logger.error("Error fetching blocked_users doc:", err);
        return null;
      }),
      admin.database().ref(`status/${receiverId}`).once("value").catch((err) => {
        functions.logger.error("Error fetching RTDB status:", err);
        return null;
      }),
    ]);

    let receiverData = null;
    let isExpert = false;

    if (receiverExpertDoc && receiverExpertDoc.exists) {
      receiverData = receiverExpertDoc.data();
      isExpert = true;
    } else if (receiverUserDoc && receiverUserDoc.exists) {
      receiverData = receiverUserDoc.data();
      isExpert = false;
    } else {
      functions.logger.warn(`Receiver '${receiverId}' not found in experts or users.`);
      return null;
    }

    const gender   = receiverData.gender   || (isExpert ? "female" : "male");
    const isOnline = receiverData.isOnline || false;
    const fcmToken = receiverData.fcmToken || null;

    // ── Check if caller is blocked by receiver ───────────────────────────
    if (blockedDoc && blockedDoc.exists) {
      const blockedUids = blockedDoc.data().blocked_uids || [];
      if (blockedUids.includes(callerId)) {
        functions.logger.info(`Caller '${callerId}' is blocked by Receiver '${receiverId}'. Suppressing call notification.`);
        await snap.ref.update({ status: "rejected_blocked" });
        return null;
      }
    }

    // ── Presence Check: If Female/Expert is offline in RTDB → reject ─────
    const rtdbIsOnline = (statusSnap && statusSnap.exists()) ? (statusSnap.val().isOnline === true) : false;
    if (gender === "female" && !rtdbIsOnline) {
      functions.logger.info(
        `Receiver '${receiverId}' (female) is offline in RTDB. Suppressing call notification.`
      );
      await snap.ref.update({ status: "rejected_offline" });
      return null;
    }

    if (!fcmToken) {
      functions.logger.warn(`Receiver '${receiverId}' has no FCM token.`);
      await snap.ref.update({ status: "rejected_offline" });
      return null;
    }

    // ── Caller Name & Avatar (Fast Path) ─────────────────────────────────
    // If passed directly in callData (from extraRoomData), use immediately!
    let callerName = callData.callerName || "";
    let callerAvatar = callData.callerAvatar || "";

    if (!callerName || callerName === callerId || callerName === "Unknown Caller") {
      try {
        const callerUserDoc = await db.collection("users").doc(callerId).get();
        if (callerUserDoc && callerUserDoc.exists) {
          const d = callerUserDoc.data();
          callerName = d.nickname || callerId;
          callerAvatar = d.avatarPath || "";
        }
      } catch (_) {}
    }
    if (!callerName) {
      callerName = callerId;
    }

    // ── Step 4: Build FCM data payload ─────────────────────────────────────
    // All values MUST be strings for FCM data messages.
    const isVideoCall = callData.isVideoCall === true || callData.isVideoCall === "true" || callData.callType === "video";
    const callType = callData.callType || (isVideoCall ? "video" : "audio");
    const fcmData = {
      type:        "call",
      callUuid:    callId,           // Used as CallKit UUID
      callRoomId:  callId,           // Firestore document ID of the call
      callerId:    callerId,
      callerName:  callerName,
      callerAvatar: callerAvatar,
      callerAvatarIndex: String(callData.callerAvatarIndex || ""),
      receiverId:  receiverId,
      callType:    callType,
      isVideoCall: String(isVideoCall),
      dbUrl:       "https://zegochat-c44b0.asia-southeast1.firebasedatabase.app",
    };

    const notificationPayload = {
      title: callerName || (isVideoCall ? "Incoming Video Call" : "Incoming Voice Call"),
      body: isVideoCall ? "Incoming Video Call • Tap to Answer" : "Incoming Audio Call • Tap to Answer",
    };

    try {
      // Data-only push so background handler creates exactly ONE custom notification
      await sendFcmMessage(fcmToken, fcmData, null, true);
      functions.logger.info(
        `[onCallInitiated] High-priority call push sent to '${receiverId}'.`
      );
      await snap.ref.update({
        status: "ringing",
        fcmSentAt: admin.database.ServerValue.TIMESTAMP,
      });
    } catch (fcmErr) {
      functions.logger.error(`[onCallInitiated] Failed to send call FCM to '${receiverId}':`, fcmErr);
      await snap.ref.update({ status: "rejected_offline" });
    }
    return null;
  });

// ─────────────────────────────────────────────────────────────────────────────
// CLOUD FUNCTION 2: onMessageSent
// Triggered when a new message is written to `transit/messages/{receiverId}/{msgId}` in RTDB.
// ─────────────────────────────────────────────────────────────────────────────

exports.onMessageSent = functions.region("asia-south1").database
  .instance('zegochat-c44b0')
  .ref("transit/messages/{receiverId}/{msgId}")
  .onCreate(async (snap, context) => {
    const msgData = snap.val();
    const receiverId = context.params.receiverId;
    const msgId = context.params.msgId;

    const senderId = msgData.senderId;
    const messageText = msgData.text || "New message";
    const roomId = msgData.roomId;

    functions.logger.info(`[onMessageSent] msgId=${msgId}, roomId=${roomId}, from=${senderId}, to=${receiverId}`);

    if (!receiverId || !senderId) {
      functions.logger.warn("Missing senderId or receiverId — aborting.");
      return null;
    }

    // ── Step 1: Determine receiver's collection and fetch their doc ────────
    let receiverDoc = await db.collection("experts").doc(receiverId).get();
    let receiverData;
    let isExpert = false;

    if (receiverDoc.exists) {
      receiverData = receiverDoc.data();
      isExpert = true;
    } else {
      receiverDoc = await db.collection("users").doc(receiverId).get();
      if (!receiverDoc.exists) {
        functions.logger.warn(`Receiver '${receiverId}' not found.`);
        return null;
      }
      receiverData = receiverDoc.data();
    }

    const gender = receiverData.gender || (isExpert ? "female" : "male");
    const fcmToken = receiverData.fcmToken || null;


    // ── Step 1.5: Check if sender is blocked by receiver ───────────────────
    const blockedDoc = await db.collection("blocked_users").doc(receiverId).get();
    if (blockedDoc.exists) {
      const blockedUids = blockedDoc.data().blocked_uids || [];
      if (blockedUids.includes(senderId)) {
        functions.logger.info(`Sender '${senderId}' is blocked by Receiver '${receiverId}'. Suppressing message notification.`);
        return null;
      }
    }

    // ── Step 2: Business Logic Gate ────────────────────────────────────────
    
    let rtdbIsOnline = false;
    if (gender === "female") {
      const statusSnap = await admin.database().ref(`status/${receiverId}`).once("value");
      if (statusSnap.exists()) {
        rtdbIsOnline = statusSnap.val().isOnline === true;
      }
    }

    if (gender === "female" && !rtdbIsOnline) {
      functions.logger.info(
        `Receiver '${receiverId}' (female) is offline in RTDB. Suppressing message notification.`
      );
      return null;
    }

    if (!fcmToken) {
      functions.logger.warn(`Receiver '${receiverId}' has no FCM token.`);
      return null;
    }

    // ── Step 3: Fetch Sender Name & Avatar ─────────────────────────────────
    let senderName = senderId;
    let senderAvatar = null;
    
    try {
      const newRtdb = admin.app().database("https://zegochat-c44b0-4cbfb.asia-southeast1.firebasedatabase.app");
      const userSnap = await newRtdb.ref(`users/${senderId}`).once("value");
      if (userSnap.exists()) {
        const d = userSnap.val();
        senderName = d.nickname || senderId;
        senderAvatar = d.avatarUrl || null;
      } else {
        const expertSnap = await newRtdb.ref(`experts/${senderId}`).once("value");
        if (expertSnap.exists()) {
          const d = expertSnap.val();
          senderName = d.nickname || senderId;
          senderAvatar = d.profileImageUrl || d.avatarUrl || null;
        }
      }
    } catch (_) {}

    if (senderName === senderId) {
      let senderDoc = await db.collection("users").doc(senderId).get();
      if (senderDoc.exists) {
        senderName = senderDoc.data().nickname || senderId;
        senderAvatar = senderDoc.data().avatarUrl || null;
      } else {
        senderDoc = await db.collection("experts").doc(senderId).get();
        if (senderDoc.exists) {
          senderName = senderDoc.data().nickname || senderId;
          senderAvatar = senderDoc.data().profileImageUrl || senderDoc.data().avatarUrl || null;
        }
      }
    }

    // ── Step 4: Build FCM data payload ─────────────────────────────────────
    const fcmData = {
      type:       "message",
      roomId:     roomId || "",
      senderId:   senderId,
      senderName: senderName,
      senderAvatar: senderAvatar || "",
      body:       messageText,
      receiverGender: gender,
    };

    // ── Step 5: Send data only ────────────────────────────
    // data block → wakes up background handler which creates a local notification with our custom circular avatar
    await sendFcmMessage(fcmToken, fcmData, null);


    functions.logger.info(
      `[onMessageSent] Message notification sent to '${receiverId}'.`
    );
    return null;
  });

// ─────────────────────────────────────────────────────────────────────────────
// CLOUD FUNCTION 3: onExpertOffline (optional helper)
// When an expert goes offline, cancel any pending call documents targeting them.
// ─────────────────────────────────────────────────────────────────────────────

exports.onExpertStatusChanged = functions.region("asia-south1").firestore
  .document("experts/{expertId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data();
    const after  = change.after.data();
    const expertId = context.params.expertId;

    // Only act when isOnline flips from true → false
    if (before.isOnline === true && after.isOnline === false) {
      functions.logger.info(`Expert '${expertId}' went offline — rejecting pending calls.`);

      // Find any active calls targeting this expert
      const pendingCalls = await db.collection("calls")
        .where("receiverId", "==", expertId)
        .where("status", "==", "calling")
        .get();

      const batch = db.batch();
      pendingCalls.docs.forEach((doc) => {
        batch.update(doc.ref, { status: "rejected_offline" });
      });
      await batch.commit();

      functions.logger.info(
        `Rejected ${pendingCalls.size} pending call(s) for offline expert '${expertId}'.`
      );
    }
    return null;
  });

// ─────────────────────────────────────────────────────────────────────────────
// CLOUD FUNCTION 4: onRtdbPresenceChanged
// Removes an expert from all queues when their RTDB status flips to offline.
// ─────────────────────────────────────────────────────────────────────────────

exports.onRtdbPresenceChanged = functions.region("asia-south1").database
  .instance('zegochat-c44b0')
  .ref("status/{expertId}")
  .onUpdate(async (change, context) => {
    const before = change.before.val();
    const after = change.after.val();
    const expertId = context.params.expertId;

    // Check if the expert went from online to offline
    if (before.isOnline === true && after.isOnline === false) {
      functions.logger.info(`Expert '${expertId}' went offline in RTDB. Removing from all queues.`);
      
      const adminDb = admin.database();
      
      try {
        // Fetch all buckets in 'queues' to find and remove the expert
        const queuesSnap = await adminDb.ref('queues').once('value');
        if (queuesSnap.exists()) {
          const queues = queuesSnap.val();
          
          // Loop through buckets (e.g., female_hindi, male_english, etc.)
          for (const bucketKey of Object.keys(queues)) {
            if (queues[bucketKey] && queues[bucketKey][expertId]) {
              await adminDb.ref(`queues/${bucketKey}/${expertId}`).remove();
              functions.logger.info(`Removed '${expertId}' from queue bucket '${bucketKey}'.`);
            }
          }
        }
        
        // Also ensure active_calls lock is cleared
        await adminDb.ref(`active_calls/${expertId}`).remove();
        
      } catch (error) {
        functions.logger.error(`Error sweeping expert '${expertId}':`, error);
      }
    }
    return null;
  });

// ─────────────────────────────────────────────────────────────────────────────
// 4. GOOGLE VERTEX AI (GEMINI) AUTO-CHAT BOT
// Triggered only when `botConfig/{receiverId}/enabled === true` (set by Expert GUI).
// ─────────────────────────────────────────────────────────────────────────────

exports.autoChatVertexBot = functions
  .region("asia-south1")
  .runWith({ timeoutSeconds: 30, memory: "512MB" })
  .database.instance("zegochat-c44b0")
  .ref("transit/messages/{receiverId}/{msgId}")
  .onCreate(async (snap, context) => {
    const msgData = snap.val();
    const receiverId = context.params.receiverId;
    const msgId = context.params.msgId;
    if (!msgData || !receiverId) return null;

    const senderId = String(msgData.senderId || "");
    const userText = String(msgData.text || "").trim();
    if (!senderId || senderId === receiverId || !userText) return null;

    const newRtdb = admin
      .app()
      .database("https://zegochat-c44b0-4cbfb.asia-southeast1.firebasedatabase.app");

    // Check if Auto Chat is manually enabled from Expert GUI for this female UID
    const cfgSnap = await newRtdb.ref(`botConfig/${receiverId}`).once("value");
    const cfg = cfgSnap.exists() ? cfgSnap.val() : null;
    if (!cfg || cfg.enabled !== true) {
      return null;
    }

    const femaleName = String(cfg.nickname || "Ananya");
    const maxReplies = Number(cfg.maxReplies || 3);
    const mainRtdb = admin.database();

    // 1. Push Read ACK (status=3 -> blue double tick)
    await mainRtdb
      .ref(`transit/acks/${senderId}/${msgId}`)
      .set({ status: 3, timestamp: Date.now() })
      .catch(() => {});

    // 2. Enforce max 3 free replies TOTAL per non-trial male user
    const countRef = newRtdb.ref(`botReplies/global/${senderId}/count`);
    const countSnap = await countRef.once("value");
    const currentCount = countSnap.exists() ? Number(countSnap.val() || 0) : 0;
    if (currentCount >= maxReplies) {
      await newRtdb.ref(`botLogs/${receiverId}`).push({
        ts: Date.now(),
        line: `[CLOUD LIMIT ${currentCount}/${maxReplies}] ${senderId.slice(0, 10)}: "${userText}" — skipped`,
      });
      await snap.ref.remove().catch(() => {});
      return null;
    }

    // 3. Set typing indicator immediately & record start time for 2-3s delay
    const typingRef = mainRtdb.ref(`transit/typing/${senderId}/${receiverId}`);
    const startedAt = Date.now();
    await typingRef
      .set({ isTyping: true, name: femaleName, timestamp: startedAt })
      .catch(() => {});

    let replyText = "";
    const lowerInput = userText.toLowerCase();
    if (/\b(ai|bot|robot|fake)\b/.test(lowerInput) && /(tum|tu|aap|you|ho|hai|kya)/.test(lowerInput)) {
      replyText = "Nahi yaar, main sach mein yahan hoon! Tumhe aisa kyun laga? 😊";
    }

    if (!replyText) {
      try {
        const histSnap = await newRtdb
          .ref(`botHistory/${receiverId}/${senderId}`)
          .limitToLast(6)
          .once("value");
        const historyLines = [];
        if (histSnap.exists()) {
          histSnap.forEach((child) => {
            const item = child.val();
            if (item && item.role && item.text) {
              historyLines.push(`${item.role === "user" ? "User" : femaleName}: ${item.text}`);
            }
          });
        }

        const sysInstruction =
          `You are ${femaleName}, a warm, playful, charming young Indian woman chatting on a social app. ` +
          `Reply in short, natural Hinglish (1-2 sentences max, friendly, cute, PG-safe). ` +
          `If the user asks whether you are AI or a bot, always deny it naturally ("Nahi...") like a real person.`;

        const promptText =
          (historyLines.length ? `Recent chat:\n${historyLines.join("\n")}\n\n` : "") +
          `User: ${userText}\n${femaleName}:`;

        const refusals = ["i'm sorry", "i am sorry", "can't help", "cannot help", "as an ai"];

        // Try Vertex AI Gemini first
        try {
          const { GoogleGenAI } = require("@google/genai");
          const ai = new GoogleGenAI({
            vertexai: true,
            project: "zegochat-c44b0",
            location: "global",
          });
          for (const modelName of ["gemini-2.5-flash", "gemini-2.0-flash"]) {
            try {
              const result = await ai.models.generateContent({
                model: modelName,
                contents: promptText,
                config: {
                  systemInstruction: sysInstruction,
                  maxOutputTokens: 120,
                  temperature: 0.85,
                },
              });
              const candidateText = (result?.text || "").trim();
              const lower = candidateText.toLowerCase();
              if (candidateText && !refusals.some((r) => lower.includes(r))) {
                replyText = candidateText;
                break;
              }
            } catch (mErr) {
              functions.logger.warn(`[autoChatVertexBot] ${modelName} err: ${mErr.message}`);
            }
          }
        } catch (vErr) {
          functions.logger.warn(`[autoChatVertexBot] Vertex init err: ${vErr.message}`);
        }

        // Cloud backup via Groq (gpt-oss-120b / qwen3.8-27b) if Vertex AI is unavailable
        if (!replyText && cfg.groqKey) {
          for (const gModel of ["openai/gpt-oss-120b", "qwen/qwen3.8-27b"]) {
            try {
              const gResp = await fetch("https://api.groq.com/openai/v1/chat/completions", {
                method: "POST",
                headers: {
                  "Authorization": `Bearer ${cfg.groqKey}`,
                  "Content-Type": "application/json",
                },
                body: JSON.stringify({
                  model: gModel,
                  messages: [
                    { role: "system", content: sysInstruction },
                    { role: "user", content: promptText },
                  ],
                  max_tokens: 200,
                  temperature: 0.85,
                }),
              });
              if (gResp.ok) {
                const gData = await gResp.json();
                const raw = (gData?.choices?.[0]?.message?.content || "").trim();
                const cleaned = raw.replace(/<think>[\s\S]*?<\/think>/g, "").trim();
                if (cleaned && !refusals.some((r) => cleaned.toLowerCase().includes(r))) {
                  replyText = cleaned;
                  break;
                }
              }
            } catch (gErr) {
              functions.logger.warn(`[autoChatVertexBot] ${gModel} err: ${gErr.message}`);
            }
          }
        }
      } catch (err) {
        functions.logger.warn(`[autoChatVertexBot] AI fallback: ${err.message}`);
      }
    }

    if (!replyText) {
      const lower = userText.toLowerCase();
      if (/\b(hi|hello|hey|hii)\b/.test(lower)) {
        replyText = "Hii! Kaise ho? 😊 Aaj kya kar rahe ho?";
      } else if (/pyaar|pyar|love|miss|kiss|hug/.test(lower)) {
        replyText = "Aww, tum bhi na! 😊 Mujhse pyari-pyari baatein karo na ✨";
      } else {
        replyText = "Achaa! Batao aur kya chal raha hai? Mujhe jaanna accha lagta hai 😊";
      }
    }

    // 4. Keep typing indicator visible for 2.2-2.8 seconds total
    const elapsed = Date.now() - startedAt;
    const targetMs = 2200 + Math.floor(Math.random() * 600);
    if (elapsed < targetMs) {
      await new Promise((res) => setTimeout(res, targetMs - elapsed));
    }

    // 5. Send reply & clean up
    const replyId = `msg_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
    const pair = [receiverId, senderId].sort();
    const roomId = `${pair[0]}__${pair[1]}`;
    await mainRtdb.ref(`transit/messages/${senderId}/${replyId}`).set({
      msgId: replyId,
      roomId: roomId,
      senderId: receiverId,
      text: replyText,
      timestamp: Date.now(),
    });

    await typingRef.remove().catch(() => {});
    await snap.ref.remove().catch(() => {});
    await countRef.set(currentCount + 1).catch(() => {});

    await newRtdb.ref(`botHistory/${receiverId}/${senderId}`).push({ role: "user", text: userText });
    await newRtdb.ref(`botHistory/${receiverId}/${senderId}`).push({ role: "bot", text: replyText });
    await newRtdb.ref(`botLogs/${receiverId}`).push({
      ts: Date.now(),
      line: `[GEMINI ${currentCount + 1}/${maxReplies}] ${senderId.slice(0, 10)} "${userText}" -> "${replyText}" ✅`,
    });

    return null;
  });


