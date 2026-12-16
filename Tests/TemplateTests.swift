import Foundation
@main enum TemplateTests {
    static func main()throws {
        var tables=[[String:String]](),fields=[String:[[String:Any]]]()
        func api(_ c:LarkCommand)throws->[String:Any] {
            if c.method=="POST" {
                let body=try JSONSerialization.jsonObject(with:c.body) as! [String:Any]
                let id="tbl"+String(tables.count)
                tables.append(["id":id,"name":body["name"] as! String])
                fields[id]=body["fields"] as? [[String:Any]]
                return [:]
            }
            if c.path.hasSuffix("/tables"){return ["tables":tables,"total":tables.count]}
            let f=fields[String(c.path.split(separator:"/").dropLast().last!)]!
            return ["fields":f,"total":f.count]
        }
        func run()throws->[String:String]{try BaseTemplate.prepare("baseFake",api)}
        let a=try run(),b=try run()
        precondition(a==b && tables.count==4 && fields["tbl3"]?.last?["link_table"] as? String=="tbl2")
        fields["tbl1"]![0]["type"]="number"
        precondition((try? run())==nil)
        tables.append(tables[0])
        precondition((try? run())==nil)
        print("PASS create four, reuse, type mismatch, duplicate")
    }
}
