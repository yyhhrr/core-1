// Standalone smoke test linked against the local CMaNGOS Classic server libraries.
// No World initialization, network service or database connection.
#include "Common.h"
#include "Database/DatabaseEnv.h"
#include "Maps/GridMap.h"
#include "MotionGenerators/MoveMap.h"
#include "MotionGenerators/MoveMapSharedDefines.h"
#include "vmap/VMapManager2.h"
#include "vmap/WorldModel.h"
#include "DetourNode.h"
#include <chrono>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <map>
#include <set>

// Symbols normally supplied by mangosd/Main.cpp. Leave all handles unopened.
DatabaseType WorldDatabase, CharacterDatabase, LoginDatabase, LogsDatabase;
uint32 realmID = 0;

namespace fs = std::filesystem;
struct Route { int id; float start[3], end[3]; };

static const char* routeStatus(dtNavMeshQuery const* query, Route const& r, bool bot, std::ostream* metrics = nullptr)
{
    dtQueryFilter filter;
    filter.setIncludeFlags(NAV_GROUND | NAV_WATER | (bot ? 0 : NAV_GROUND_STEEP | NAV_MAGMA_SLIME));
    filter.setExcludeFlags(bot ? NAV_MAGMA_SLIME | NAV_GROUND_STEEP : 0);
    if (bot) filter.setAreaCost(NAV_AREA_WATER, 20.0f);
    // Match the near/far lookup in Classic PathFinder::GetPolyByLocation.
    auto nearest = [&](float const* point, dtPolyRef& ref, float* closest)
    {
        for (float bound : {5.f, 10.f})
        {
            const float extent[] = {bound,bound,bound};
            if (dtStatusSucceed(query->findNearestPoly(point,extent,&filter,&ref,closest)) && ref)
                return true;
        }
        return false;
    };
    dtPolyRef a = 0, b = 0, path[512];
    float p[3], q[3];
    int count = 0;
    if (!query || !nearest(r.start,a,p) || !nearest(r.end,b,q))
    {
        if (metrics) *metrics << "0,0,0,0,";
        return "off";
    }
    using Clock = std::chrono::steady_clock;
    auto begin = metrics ? Clock::now() : Clock::time_point{};
    auto status = query->findPath(a,b,p,q,&filter,path,&count,512);
    if (metrics)
    {
        auto ns = std::chrono::duration_cast<std::chrono::nanoseconds>(Clock::now()-begin).count();
        *metrics << ns << ',' << count << ',' << !!(status & DT_OUT_OF_NODES)
                 << ',' << !!(status & DT_BUFFER_TOO_SMALL) << ',';
    }
    if (dtStatusFailed(status)) return "error";
    return count && path[count-1] == b ? "ok" : "partial";
}

int main(int argc, char** argv)
{
    if (argc != 4 && argc != 5) return 2;
    const bool benchmark = argc == 5 && std::string(argv[4]) == "--budget";
    const int only = argc == 5 && !benchmark ? std::stoi(argv[4]) : -1;
    const std::string base = fs::absolute(argv[1]).generic_string() + "/";
    std::ifstream input(argv[2]);
    std::ofstream report(argv[3]);
    if (!input || !report) return 2;
    std::map<int,std::vector<Route>> routes;
    int m;
    Route r;
    // World coordinates x,y,z -> Detour y,z,x.
    while (input >> r.id >> m >> r.start[2] >> r.start[0] >> r.start[1]
             >> r.end[2] >> r.end[0] >> r.end[1]) routes[m].push_back(r);
    if (!input.eof() || routes.empty()) return 2;
    int terrain=0, models=0, vtiles=0, tiles=0, go=0, checked=0;
    std::set<int> ids, nav;
    std::map<int,std::set<std::string>> vt, mt;
    for (auto const& f : fs::directory_iterator(base+"maps"))
    {
        if (f.path().extension() != ".map") continue;
        GridMap grid;
        if (!grid.loadData(f.path().string().c_str())) return 3;
        ++terrain;
    }
    for (auto const& f : fs::directory_iterator(base+"vmaps"))
    {
        auto e = f.path().extension(), s = f.path().stem();
        if (e == ".vmtree") ids.insert(std::stoi(s.string()));
        if (e == ".vmtile") vt[std::stoi(s.string())].insert(s.string());
        if (e == ".vmo" || e == ".m2")
        {
            VMAP::WorldModel model;
            if (!model.readFile(f.path().string())) { std::cerr << f.path(); return 4; }
            ++models;
        }
    }
    MMAP::MMapManager mgr;
    for (auto const& f : fs::directory_iterator(base+"mmaps"))
    {
        auto s = f.path().stem().string();
        if (f.path().extension() == ".mmap") nav.insert(std::stoi(s));
        if (f.path().extension() != ".mmtile") continue;
        if (s.starts_with("go"))
        {
            if (!mgr.loadGameObject(base,std::stoi(s.substr(2)))) return 5;
            ++go;
        }
        else mt[std::stoi(s.substr(0,3))].insert(s);
    }
    if (!terrain || !models || ids.empty() || ids != nav) return 6;
    if (only >= 0)
    {
        if (!ids.count(only)) return 6;
        ids = {only};
    }
    else if (mt.size()!=nav.size() || go!=12) return 6;
    if (benchmark)
    {
        report << "id,map,nodes,ns,polys,exhausted,truncated,bot\n";
        for (int nodes : {1024,2048,4096})
        {
            dtNodePool pool(nodes, nodes/4);
            dtNodeQueue queue(nodes);
            std::cout << nodes << " pool+queue bytes " << pool.getMemUsed()+queue.getMemUsed() << std::endl;
        }
    }
    else report << "id,map,bot,creature\n";
    for (int id : ids)
    {
        VMAP::VMapManager2 vm;
        auto path=base+"vmaps";
        if (vt[id].empty() && vm.loadMap(path.c_str(),id,32,32)!=VMAP::VMAP_LOAD_RESULT_OK) return 7;
        for (auto const& s : vt[id])
        {
            int y=std::stoi(s.substr(4,2)), x=std::stoi(s.substr(7,2));
            if (vm.loadMap(path.c_str(),id,x,y)!=VMAP::VMAP_LOAD_RESULT_OK || !vm.IsTileLoaded(id,x,y))
            { std::cerr << "bad vmap " << s; return 8; }
            ++vtiles;
        }
        vm.unloadMap(id);
        if (mt[id].empty() || !mgr.loadMapInstance(base,id,0)) return 9;
        for (auto const& s : mt[id])
        {
            int x=std::stoi(s.substr(3,2)), y=std::stoi(s.substr(5,2));
            if (!mgr.loadMap(base,id,x,y)) { std::cerr << "bad mmap " << s; return 10; }
            ++tiles;
        }
        auto query=mgr.GetNavMeshQuery(id,0);
        if (!query) return 11;
        if (benchmark)
        {
            // Rotate budget order between maps to reduce warm-cache bias.
            for (int run=0; run<3; ++run)
            {
                const int nodes = 1024 << ((id+run)%3);
                dtNavMeshQuery trial;
                if (dtStatusFailed(trial.init(mgr.GetNavMesh(id), nodes))) return 11;
                for (auto const& route : routes[id])
                {
                    report << route.id << ',' << id << ',' << nodes << ',';
                    auto result = routeStatus(&trial,route,true,&report);
                    report << result << '\n';
                    if (!run) ++checked;
                }
            }
        }
        else for (auto const& route : routes[id])
        {
            report << route.id << ',' << id << ',' << routeStatus(query,route,true)
                   << ',' << routeStatus(query,route,false) << '\n';
            ++checked;
        }
        auto mesh=mgr.GetNavMesh(id);
        size_t edges=0, connections=0, linked=0;
        for (int i=0; i<mesh->getMaxTiles(); ++i)
        {
            auto t=mesh->getTile(i);
            if (!t || !t->header) continue;
            for (int j=0; j<t->header->polyCount; ++j)
            {
                auto const& poly=t->polys[j];
                int links=0;
                for (auto k=poly.firstLink; k!=DT_NULL_LINK; k=t->links[k].next)
                {
                    if (k>=unsigned(t->header->maxLinkCount) || ++links>t->header->maxLinkCount) return 13;
                    if (t->links[k].side!=0xff) ++edges;
                }
                if (poly.getType()==DT_POLYTYPE_OFFMESH_CONNECTION)
                {
                    ++connections;
                    if (links>=2) ++linked;
                }
            }
        }
        std::cout << "map " << id << " tiles " << mt[id].size() << " routes " << routes[id].size()
                  << " boundary_links " << edges << " offmesh " << linked << "/" << connections << std::endl;
        mgr.unloadMapInstance(id,0);
        mgr.unloadMap(id);
        if (mgr.getLoadedTilesCount()!=0) return 12;
    }
    std::cout << "OK maps=" << ids.size() << " terrain=" << terrain << " models=" << models
              << " vtiles=" << vtiles << " tiles=" << tiles << " transports=" << go
              << " routes=" << checked << std::endl;
    return !report || !checked;
}
