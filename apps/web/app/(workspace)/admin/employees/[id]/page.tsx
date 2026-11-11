import { PersonDetail } from "../../../../../components/admin-people";
export default async function Page({params}:{params:Promise<{id:string}>}) {const {id}=await params;return <PersonDetail id={id}/>;}
