import Foundation

enum BaseTemplate {
    typealias Row=[String:Any]
    static func text(_ name:String)->Row {["name":name,"type":"text"]}
    static func number(_ name:String)->Row {["name":name,"type":"number"]}
    static func date(_ name:String)->Row {["name":name,"type":"datetime","style":["format":"yyyy-MM-dd"]]}
    static func choice(_ name:String,_ names:[String]=["S","A","B"])->Row {
        ["name":name,"type":"select","multiple":false,"options":names.map{["name":$0]}]
    }
    static var metadata:[Row]{[number("同步版本"),choice("归档状态",["正常","归档"])]}
    static var tables:[(String,[Row])] {[
        ("任务清单",["任务ID","标题","优先级","状态","日期"].map(text)),
        ("灵感收集",[text("灵感ID"),text("灵感原文"),
            ["name":"标签","type":"select","multiple":true,"options":IdeaTarget.allowed.map{["name":$0]}],
            ["name":"收录时间","type":"datetime","style":["format":"yyyy-MM-dd HH:mm"]]]),
        ("成果库",[text("成果名称"),choice("当前等级"),date("首次达成"),choice("分类",IdeaTarget.allowed),date("最近成长"),number("成长次数"),text("成果ID"),number("达成年份")]+metadata),
        ("成果里程碑",[text("里程碑名称"),date("发生日期"),choice("变化类型",["进展","调级","进展并调级"]),choice("原等级"),choice("新等级"),text("里程碑ID"),number("发生年份")]+metadata)
    ]}
    static func prepare(_ base:String,_ api:Outbox.Request)throws->[String:String] {
        guard SyncSettings(base:base,table:"tblCheck").valid else{throw SyncFailure.paused}
        let path="/open-apis/base/v3/bases/"+base+"/tables"
        func list(_ suffix:String="",_ key:String="tables")throws->[Row] {
            let raw=try api(.init(method:"GET",path:path+suffix,body:Data("{}".utf8),token:nil))
            guard let rows=raw[key] as? [Row],raw["total"] as? Int==rows.count else{throw SyncFailure.paused}
            return rows
        }
        func inspect()throws->[String:String] {
            let all=try list()
            var result=[String:String]()
            for (name,schema) in tables {
                let matches=all.filter{$0["name"] as? String==name}
                if matches.isEmpty {continue}
                guard matches.count==1,let id=matches[0]["id"] as? String,
                      SyncSettings(base:base,table:id).valid else{throw SyncFailure.conflict}
                let fields=try list("/"+id+"/fields","fields")
                for expected in schema {
                    let matches=fields.filter{($0["name"] as? String)==(expected["name"] as? String)}
                    guard matches.count==1,let field=matches.first,
                          field["type"] as? String==expected["type"] as? String else{throw SyncFailure.conflict}
                    if let multi=expected["multiple"] as? Bool {
                        let tags=(field["options"] as? [Row] ?? []).compactMap{$0["name"] as? String}
                        let wanted=(expected["options"] as? [Row] ?? []).compactMap{$0["name"] as? String}
                        guard field["multiple"] as? Bool==multi,Set(wanted).isSubset(of:tags) else{throw SyncFailure.conflict}
                    }
                }
                result[name]=id
            }
            return result
        }
        let existing=try inspect()
        func verifyLink(_ ids:[String:String])throws {
            guard let master=ids["成果库"],let child=ids["成果里程碑"] else{throw SyncFailure.conflict}
            let cols=try list("/"+child+"/fields","fields")
            let links=cols.filter{$0["name"] as? String=="所属成果"}
            guard links.count==1,links[0]["link_table"] as? String==master,
                  links[0]["bidirectional"] as? Bool==true,links[0]["type"] as? String=="link" else{throw SyncFailure.conflict}
        }
        if existing.count==tables.count {try verifyLink(existing);return existing}
        guard existing["成果里程碑"]==nil else{throw SyncFailure.conflict}
        for (name,fields) in tables where existing[name]==nil {
            var columns=fields
            if name=="成果里程碑" {
                guard let master=try inspect()["成果库"] else{throw SyncFailure.paused}
                columns.append(["type":"link","name":"所属成果","link_table":master,"bidirectional":true,"bidirectional_link_field_name":"成长记录"])
            }
            let body=try JSONSerialization.data(withJSONObject:["name":name,"fields":columns])
            _=try api(.init(method:"POST",path:path,body:body,token:nil))
        }
        let result=try inspect()
        guard result.count==tables.count else{throw SyncFailure.paused}
        try verifyLink(result)
        return result
    }
}
