import { dispatch } from "../../../../server/api";

export const runtime="nodejs";
export const dynamic="force-dynamic";
// Heavy report exports and Beyond Bot run on this route.
export const maxDuration=300;
async function handler(request:Request,context:{params:Promise<{path:string[]}>}) {
  return dispatch(request,(await context.params).path);
}
export { handler as GET, handler as POST, handler as PATCH, handler as DELETE };
