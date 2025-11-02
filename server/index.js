const express = require('express');
const cors = require('cors');
const { MongoClient } = require('mongodb');
const bodyParser = require('body-parser');
require('dotenv').config();

const app = express();
app.use(cors());
app.use(bodyParser.json());

const MONGODB_URI = process.env.MONGODB_URI || 'mongodb://localhost:27017/payment_suno';
const PORT = process.env.PORT || 8081;

// Track last checked document timestamp
let lastCheckedTimestamp = new Date();

let db;
const sseClients = new Set();

async function start() {
  const client = new MongoClient(MONGODB_URI);
  await client.connect();
  db = client.db();
  console.log('Connected to MongoDB');

  // Set up periodic checking for new documents
  setInterval(async () => {
    try {
      const newDocs = await db.collection('groceryPayments')
        .find({
          createdAt: { $gt: lastCheckedTimestamp }
        })
        .sort({ createdAt: 1 })
        .toArray();

      if (newDocs.length > 0) {
        // Update last checked timestamp to the latest document's timestamp
        lastCheckedTimestamp = newDocs[newDocs.length - 1].createdAt;

        // Broadcast each new document to SSE clients
        for (const doc of newDocs) {
          const data = JSON.stringify({
            type: 'new-transaction',
            id: doc._id,
            payload: doc
          });

          for (const clientRes of sseClients) {
            try {
              clientRes.write(`data: ${data}\n\n`);
            } catch (e) {
              // ignore write errors; client cleanup happens on close
            }
          }
        }
      }
    } catch (error) {
      console.error('Error checking for new documents:', error);
    }
  }, 1000); // Check every second

  // Add index on createdAt field for better query performance
  app.on('listening', async () => {
    try {
      await db.collection('groceryPayments').createIndex({ createdAt: 1 });
    } catch (error) {
      console.error('Error creating index:', error);
    }
  });

  app.post('/api/submit', async (req, res) => {
    try {
      const payload = req.body;
      // expected payload: { items: [{name, amount, qty, datetime}], total, payerName }
      if (!payload || !Array.isArray(payload.items) || payload.items.length === 0) {
        return res.status(400).json({ error: 'Invalid payload: items required' });
      }

      // server-side compute total from items to avoid tampering
      let computedTotal = 0;
      for (const it of payload.items) {
        const amount = Number(it.amount) || 0;
        const qty = parseInt(it.qty || 1, 10) || 1;
        const itemTotal = amount * qty;
        // normalize item object
        it.amount = amount;
        it.qty = qty;
        it.total = itemTotal;
        computedTotal += itemTotal;
      }

      // attach server-side fields
      payload.total = computedTotal;
      payload.payerName = payload.payerName ? String(payload.payerName).trim() : 'Unknown';
      payload.createdAt = new Date();

      const result = await db.collection('groceryPayments').insertOne(payload);
      
      // Immediately broadcast to SSE clients for real-time voice announcement
      const data = JSON.stringify({ 
        type: 'new-transaction',
        id: result.insertedId,
        payload: {
          ...payload,
          _id: result.insertedId
        }
      });
      
      for (const clientRes of sseClients) {
        try {
          clientRes.write(`data: ${data}\n\n`);
        } catch (e) {
          // ignore write errors; client cleanup happens on close
        }
      }

      return res.json({ success: true, id: result.insertedId, total: computedTotal });
    } catch (err) {
      console.error(err);
      return res.status(500).json({ error: 'Server error' });
    }
  });

  // SSE stream for real-time updates
  app.get('/api/stream', (req, res) => {
    res.setHeader('Content-Type', 'text/event-stream');
    res.setHeader('Cache-Control', 'no-cache');
    res.setHeader('Connection', 'keep-alive');
    res.flushHeaders && res.flushHeaders();

    // send a comment to keep the connection alive
    res.write(': connected\n\n');

    sseClients.add(res);

    req.on('close', () => {
      sseClients.delete(res);
    });
  });

  // Fetch transactions with optional filters: from, to (ISO dates), payerName
  app.get('/api/transactions', async (req, res) => {
    try {
      const { from, to, payerName } = req.query;
      const q = {};
      if (payerName) q.payerName = { $regex: new RegExp(String(payerName), 'i') };
      if (from || to) {
        q.createdAt = {};
        if (from) q.createdAt.$gte = new Date(from);
        if (to) q.createdAt.$lte = new Date(to);
      }

      const docs = await db.collection('groceryPayments').find(q).project({ items: 1, total: 1, payerName: 1, createdAt: 1 }).sort({ createdAt: -1 }).limit(200).toArray();
      res.json(docs);
    } catch (err) {
      console.error(err);
      res.status(500).json({ error: 'Server error' });
    }
  });

  // Bind to 0.0.0.0 so the server is reachable from other devices on the LAN
  app.listen(PORT, '0.0.0.0', () => console.log(`Server listening on port ${PORT}`));
}

start().catch(err => {
  console.error('Failed to start server', err);
  process.exit(1);
});
