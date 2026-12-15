jest.mock("pg", () => {
  const query = jest.fn().mockResolvedValue({ rows: [] });
  return { Pool: jest.fn(() => ({ query, on: jest.fn() })), __query: query };
});

process.env.DATABASE_URL = "postgres://user:pass@localhost:5432/test";

const { __query } = require("pg");
const db = require("../src/db");

describe("readiness check", () => {
  test("ping queries the items table, not only the connection", async () => {
    await db.ping();
    const statements = __query.mock.calls.map((call) => call[0]);
    expect(statements.some((sql) => /FROM items/.test(sql))).toBe(true);
  });
});