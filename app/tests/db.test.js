const request = require("supertest");

jest.mock("../src/db", () => ({
  ping: jest.fn(),
  listItems: jest.fn(),
  createItem: jest.fn(),
  logError: jest.fn(),
}));

const db = require("../src/db");
const app = require("../src/app");

beforeEach(() => jest.resetAllMocks());

describe("database-backed endpoints", () => {
  test("/health never touches the database", async () => {
    const res = await request(app).get("/health");
    expect(res.status).toBe(200);
    expect(db.ping).not.toHaveBeenCalled();
  });

  test("/ready returns 200 when the database answers", async () => {
    db.ping.mockResolvedValue();
    const res = await request(app).get("/ready");
    expect(res.status).toBe(200);
  });

  test("/ready returns 503 when the database is down", async () => {
    db.ping.mockRejectedValue(new Error("connection refused"));
    const res = await request(app).get("/ready");
    expect(res.status).toBe(503);
  });

  test("GET /items returns the stored items", async () => {
    db.listItems.mockResolvedValue([{ id: 1, name: "first" }]);
    const res = await request(app).get("/items");
    expect(res.status).toBe(200);
    expect(res.body).toEqual([{ id: 1, name: "first" }]);
  });

  test("POST /items rejects an empty name", async () => {
    const res = await request(app).post("/items").send({ name: "  " });
    expect(res.status).toBe(400);
    expect(db.createItem).not.toHaveBeenCalled();
  });

  test("POST /items creates an item", async () => {
    db.createItem.mockResolvedValue({ id: 2, name: "second" });
    const res = await request(app).post("/items").send({ name: "second" });
    expect(res.status).toBe(201);
    expect(res.body.name).toBe("second");
  });
});
