import PhysicalOrders, {type OrderQuery} from "@/app/components/physical-orders";
export default async function Page({searchParams}:{searchParams:Promise<OrderQuery>}) {
 return <PhysicalOrders admin={false} query={await searchParams}/>;
}
