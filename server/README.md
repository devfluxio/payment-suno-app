Payment Suno - Server

This minimal Node/Express server accepts grocery submissions and saves them to MongoDB.

Setup
1. Copy `.env.example` to `.env` and set `MONGODB_URI` and `PORT` if needed.
2. Install dependencies:

```powershell
cd server
npm install
```

3. Start the server:

```powershell
npm run start
# or for development with nodemon
npm run dev
```

Endpoints
- POST /api/submit
  - Body: { items: [{name, amount, datetime}], total }
  - Response: { success: true, id }
- GET /api/list
  - Returns recent saved submissions

Notes
- For Android emulator use `http://10.0.2.2:8080` as server host.
- For running on a real device, replace the server URL in the Flutter app with your PC's LAN IP (e.g., http://192.168.0.5:8080) and ensure firewall allows incoming connections to that port.
