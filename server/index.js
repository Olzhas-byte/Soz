import { makeServer } from "./app.js";
import { Limits } from "./limits.js";
import { findTasks } from "./tasks.js";

const limits = new Limits({ dollarsPerDay: Number(process.env.DOLLARS_PER_DAY ?? 1) });
const server = makeServer({ findTasks, limits });
server.requestTimeout = 30_000;
const port = Number(process.env.PORT ?? 3000);
server.listen(port, () => console.log(`listening on ${port}`));
process.on("SIGTERM", () => server.close(() => process.exit(0)));
